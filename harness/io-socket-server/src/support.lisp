(in-package #:harness-demos-io-socket-server)

;;; Output, timing, threads joined with a deadline, octet lines, addresses.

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

(defun now ()
  (/ (float (get-internal-real-time) 1d0) internal-time-units-per-second))

(defmacro timed (&body body)
  "→ (values result-or-error seconds). An ERROR is returned, not signalled."
  (let ((start (gensym)))
    `(let ((,start (now)))
       (let ((result (handler-case (progn ,@body) (error (e) e))))
         (values result (- (now) ,start))))))

(defun ms (seconds) (round (* 1000 seconds)))

(defun describe-condition (c)
  (format nil "~s: ~a" (type-of c) c))

;;; Threads. Every join has a deadline: JOIN-WITHIN never blocks past it.

(defstruct (task (:constructor %make-task (name)))
  name thread (state :running) result)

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

;;; Octets and lines.

(defun octets (n &optional (fill 0))
  (make-array n :element-type '(unsigned-byte 8) :initial-element fill))

(defun utf8 (string) (babel:string-to-octets string :encoding :utf-8))

(defun text (octets &key (start 0) end)
  (babel:octets-to-string octets :encoding :utf-8 :start start :end end))

(defun write-line-octets (line stream)
  (write-sequence (utf8 (format nil "~a~%" line)) stream)
  (force-output stream))

(defun read-line-octets (stream)
  "One LF-terminated UTF-8 line without the LF, or NIL at end of file."
  (let ((buf (make-array 64 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (loop for b = (read-byte stream nil nil)
          do (cond ((null b) (return (and (plusp (length buf)) (text (coerce buf '(simple-array (unsigned-byte 8) (*)))))))
                   ((= b 10) (return (text (coerce buf '(simple-array (unsigned-byte 8) (*))))))
                   (t (vector-push-extend b buf))))))

;;; Addresses.

(defun address-string (octets)
  "Dotted IPv4 or compressed IPv6 text for an octet vector of 4 or 16."
  (if (= 4 (length octets))
      (format nil "~{~d~^.~}" (coerce octets 'list))
      (let* ((groups (loop for i below 16 by 2
                           collect (+ (* 256 (aref octets i)) (aref octets (1+ i)))))
             (best-start nil) (best-len 1))
        ;; the longest run of zero groups (length > 1) becomes ::
        (loop for i below 8
              do (let ((len (loop for j from i below 8 while (zerop (nth j groups)) count t)))
                   (when (> len best-len) (setf best-start i best-len len))))
        (if best-start
            (format nil "~(~{~x~^:~}::~{~x~^:~}~)"
                    (subseq groups 0 best-start) (subseq groups (+ best-start best-len)))
            (format nil "~(~{~x~^:~}~)" groups)))))

(defun ipv6-loopback-p ()
  "→ T, or the reason this host cannot listen on ::1."
  (handler-case (progn (ios:close-listener (ios:socket-listen "::1" 0)) t)
    (error (e) (format nil "~a" e))))

;;; Temporary directory, shown as <tmp>.

(defvar *tmp* nil)

(defun call-with-tmp (fn)
  (let ((*tmp* (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "io-socket-demo-~36r" (random (expt 36 8) (make-random-state t)))
                                 (uiop:temporary-directory)))))
    (ensure-directories-exist *tmp*)
    (unwind-protect (funcall fn)
      (uiop:delete-directory-tree *tmp* :validate t :if-does-not-exist :ignore))))

(defun tmp-file (name) (namestring (merge-pathnames name *tmp*)))

(defun shown-path (path)
  "PATH with the temporary directory as <tmp>/."
  (let ((tmp (namestring *tmp*)))
    (if (and (>= (length path) (length tmp)) (string= tmp path :end2 (length tmp)))
        (concatenate 'string "<tmp>/" (subseq path (length tmp)))
        path)))

(defparameter *ragged-eof-issue* 27
  "The io-protocol issue about a TLS peer that closes without close_notify.")
