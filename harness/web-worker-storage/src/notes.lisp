(in-package #:web-worker-notes)

;;; Notes, one on each line of a file below the mount. Nothing here knows the browser: the
;;; file is written with WITH-OPEN-FILE and read with cl-stack-pathlib.

(defvar *problem* nil
  "Why the notes are not kept: the report of a STORAGE-ERROR, or NIL.")

(defun below-mount (name)
  (merge-pathnames name (storage:storage-mount storage:*storage*)))

(defun notes ()
  (let ((file (below-mount "notes.txt")))
    (if (path:exists-p file)
        (path:read-lines file)
        '())))

(defun object (&rest plist)
  (loop with table = (make-hash-table :test 'equal)
        for (key value) on plist by #'cddr
        do (setf (gethash key table) value)
        finally (return table)))

(defun state (&optional saved)
  "What the page shows. SAVED is what FLUSH returned."
  (object "notes" (coerce (notes) 'vector)
          "kind" (storage:storage-kind storage:*storage*)
          "file" (namestring (below-mount "notes.txt"))
          "saved" (if saved (string-downcase saved) :null)
          "problem" (or *problem* :null)))

(defmacro noting-problems (&body body)
  "Run BODY. A STORAGE-ERROR is kept for the page, and the restart CONTINUE goes on: with
files in memory when nothing could be mounted, with an unsaved change when a flush failed."
  `(handler-bind ((storage:storage-error
                    (lambda (condition)
                      (setf *problem* (princ-to-string condition))
                      (continue condition))))
     ,@body))

(defun flush ()
  "The state after a flush."
  (unless (string= "memory" (storage:storage-kind storage:*storage*))
    (setf *problem* nil))
  (state (noting-problems (storage:flush))))

;;; What the page calls.

(bridge:define-operation "notes" (args)
  (declare (ignore args))
  (state))

(bridge:define-operation "add" (text)
  (with-open-file (out (below-mount "notes.txt") :direction :output :if-exists :append
                                                 :if-does-not-exist :create)
    (write-line (substitute #\Space #\Newline text) out))
  (flush))

(bridge:define-operation "forget" (args)
  (declare (ignore args))
  ;; CLEAR-STORAGE deletes what is stored; in memory only there is just the file.
  (when (path:exists-p (below-mount "notes.txt"))
    (delete-file (below-mount "notes.txt")))
  (state (noting-problems (storage:clear-storage))))

;;; For web/measure.js: write a file of random octets and time its flush.
(bridge:define-operation "save-file" (args)
  (let ((octets (make-array (gethash "bytes" args) :element-type '(unsigned-byte 8))))
    (map-into octets (lambda () (random 256)))
    (with-open-file (out (below-mount (gethash "name" args)) :direction :output
                                                              :if-exists :supersede
                                                              :element-type '(unsigned-byte 8))
      (write-sequence octets out))
    (let ((began (get-internal-real-time)))
      (flush)
      (/ (* 1000d0 (- (get-internal-real-time) began)) internal-time-units-per-second))))

;;; What the worker's script calls: text in, text out.

(defun start (config-file)
  "Return how octets cross the bridge: native when the worker's script called jsBridge.attach."
  (noting-problems (worker:start-app config-file :storage t))
  (if (bridge:bridge-octets-p bridge:*js-bridge*) "native" "base64"))

(defun entry (text)
  (worker:serve-message text))
