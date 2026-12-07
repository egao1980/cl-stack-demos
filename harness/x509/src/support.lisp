(in-package #:harness-demos-x509)

;;; Output, checks, threads, files and small formatters.

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title "")
  (finish-output))

(defun section (title)
  (format t "~&~%-- ~a~%" title)
  (finish-output))

(defun note (fmt &rest args)
  (format t "~&  ~?~%" fmt args)
  (finish-output))

(defvar *checks* 0)
(defvar *failures* '())

(defun check (label ok)
  "Count and print one check."
  (incf *checks*)
  (unless ok (push label *failures*))
  (note "[~:[FAIL~;ok~]] ~a" ok label)
  ok)

(defun describe-condition (c)
  (format nil "~s: ~a" (type-of c) (substitute #\Space #\Newline (princ-to-string c))))

(defmacro outcome (&body body)
  "→ the value of BODY, or the ERROR it signalled (not re-signalled)."
  `(handler-case (progn ,@body) (error (e) e)))

(defun show (thing)
  "A value or a condition, short."
  (let ((s (if (typep thing 'condition)
               (describe-condition thing)
               (prin1-to-string thing))))
    (if (> (length s) 140) (concatenate 'string (subseq s 0 137) "...") s)))

;;; Threads, joined with a deadline.

(defstruct (task (:constructor %make-task (name)))
  name thread (state :running) result)

(defun now ()
  (/ (float (get-internal-real-time) 1d0) internal-time-units-per-second))

(defun spawn (name fn)
  "Run FN in a new thread. An error in it becomes the task's result."
  (let ((task (%make-task name)))
    (setf (task-thread task)
          (bt2:make-thread (lambda ()
                             (setf (task-result task)
                                   (handler-case (funcall fn) (error (e) e)))
                             (setf (task-state task) :done))
                           :name name))
    task))

(defun join-within (task seconds)
  "→ TASK's result, or :STILL-RUNNING when it did not finish within SECONDS."
  (loop with end = (+ (now) seconds)
        until (or (eq (task-state task) :done) (> (now) end))
        do (sleep 0.005))
  (if (eq (task-state task) :done)
      (progn (bt2:join-thread (task-thread task)) (task-result task))
      (progn (note "!! thread ~s still running after ~a s" (task-name task) seconds)
             :still-running)))

;;; Octets, hex, times.

(defun utf8 (string) (babel:string-to-octets string :encoding :utf-8))

(defun text (octets) (babel:octets-to-string octets :encoding :utf-8))

(defun hex (octets &optional (separator ""))
  (format nil (format nil "~~{~~(~~2,'0x~~)~~^~a~~}" separator) (coerce octets 'list)))

(defun short-hex (octets)
  (let ((h (hex octets)))
    (if (> (length h) 32)
        (format nil "~a…~a" (subseq h 0 16) (subseq h (- (length h) 8)))
        h)))

(defun iso-time (universal-time)
  (multiple-value-bind (s mi h d mo y) (decode-universal-time universal-time 0)
    (format nil "~4,'0d-~2,'0d-~2,'0dT~2,'0d:~2,'0d:~2,'0dZ" y mo d h mi s)))

(defun write-line-octets (line stream)
  (write-sequence (utf8 (format nil "~a~%" line)) stream)
  (force-output stream))

(defun read-line-octets (stream)
  "One LF-terminated UTF-8 line without the LF, or NIL at end of file."
  (let ((buf (make-array 64 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (loop for b = (read-byte stream nil nil)
          do (cond ((null b)
                    (return (and (plusp (length buf))
                                 (text (coerce buf '(simple-array (unsigned-byte 8) (*)))))))
                   ((= b 10) (return (text (coerce buf '(simple-array (unsigned-byte 8) (*))))))
                   (t (vector-push-extend b buf))))))

;;; Temporary directory, shown as <tmp>.

(defvar *tmp* nil)

(defun call-with-tmp (fn)
  (let ((*tmp* (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "x509-demo-~36r"
                                         (random (expt 36 8) (make-random-state t)))
                                 (uiop:temporary-directory)))))
    (ensure-directories-exist *tmp*)
    (unwind-protect (funcall fn)
      (uiop:delete-directory-tree *tmp* :validate t :if-does-not-exist :ignore))))

(defun tmp-file (name) (namestring (merge-pathnames name *tmp*)))

(defun shown (path)
  "PATH with the temporary directory as <tmp>/."
  (let ((path (namestring path))
        (tmp (namestring *tmp*)))
    (if (and (>= (length path) (length tmp)) (string= tmp path :end2 (length tmp)))
        (concatenate 'string "<tmp>/" (subseq path (length tmp)))
        path)))

(defun save (name data)
  "Write DATA (a string or octets) to <tmp>/NAME. → the namestring."
  (let ((path (tmp-file name)))
    (if (stringp data)
        (with-open-file (out path :direction :output :if-exists :supersede)
          (write-string data out))
        (with-open-file (out path :direction :output :if-exists :supersede
                                  :element-type '(unsigned-byte 8))
          (write-sequence data out)))
    (note "wrote ~a (~d ~a)" (shown path) (length data) (if (stringp data) "chars" "octets"))
    path))

(defun file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((buf (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence buf in)
      buf)))

;;; External commands (openssl, uv), with the temporary path hidden.

(defun run-command (args &key (timeout 120))
  "→ (values exit-code stdout stderr)."
  (proc:run args :output :string :error-output :string :timeout timeout))

(defun output-lines (string)
  (let ((s (string-right-trim '(#\Newline #\Return) (or string ""))))
    (if (string= s "")
        '()
        (mapcar (lambda (line) (string-right-trim '(#\Return) line))
                (uiop:split-string s :separator '(#\Newline))))))

(defun hide-tmp (line)
  (let* ((tmp (namestring *tmp*))
         (at (search tmp line)))
    (if at
        (hide-tmp (concatenate 'string (subseq line 0 at) "<tmp>/"
                               (subseq line (+ at (length tmp)))))
        line)))
