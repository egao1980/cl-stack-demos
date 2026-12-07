(in-package #:harness-demos-io-socket-lisps)

;;; Output, checks, threads joined with a deadline, octets, this process.
;;; Portable: loaded on SBCL, CCL, ECL and ABCL.

(defvar *tmp* nil "The demo's socket directory under /tmp, with a trailing slash.")

(defun lisp-name ()
  #+sbcl "SBCL" #+ccl "CCL" #+ecl "ECL" #+abcl "ABCL"
  #-(or sbcl ccl ecl abcl) (lisp-implementation-type))

(defun replace-all (string old new)
  (with-output-to-string (o)
    (loop with start = 0
          for at = (search old string :start2 start)
          do (write-string string o :start start :end (or at (length string)))
             (if at
                 (progn (write-string new o) (setf start (+ at (length old))))
                 (return)))))

(defun scrub (string)
  "STRING with the socket directory as <tmp>/ and the home directory as ~/."
  (let ((s string))
    (when *tmp*
      (setf s (replace-all s (concatenate 'string "/private" *tmp*) "<tmp>/"))
      (setf s (replace-all s *tmp* "<tmp>/")))
    (replace-all s (namestring (user-homedir-pathname)) "~/")))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title "")
  (finish-output))

(defun section (fmt &rest args)
  (format t "~&~%-- ~a~%" (scrub (format nil "~?" fmt args)))
  (finish-output))

(defun note (fmt &rest args)
  (format t "~&  ~a~%" (scrub (format nil "~?" fmt args)))
  (finish-output))

(defvar *checks* 0)
(defvar *failures* '())

(defun check (label ok)
  "Count and print one check. → OK."
  (incf *checks*)
  (unless ok (push (format nil "~a: ~a" (lisp-name) label) *failures*))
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

(defun one-line (string)
  (substitute #\Space #\Newline (substitute #\Space #\Return string)))

(defun describe-condition (c)
  "TYPE: report, on one line."
  (format nil "~s: ~a" (type-of c) (one-line (princ-to-string c))))

;;; Threads. Every join has a deadline.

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

;;; Octets, text, lines.

(defun octets (n &optional (fill 0))
  (make-array n :element-type '(unsigned-byte 8) :initial-element fill))

(defun utf8 (string) (babel:string-to-octets string :encoding :utf-8))

(defun text (octets &key (start 0) end)
  (babel:octets-to-string (coerce octets '(simple-array (unsigned-byte 8) (*)))
                          :encoding :utf-8 :start start :end end))

(defun write-line-octets (line stream)
  (write-sequence (utf8 (format nil "~a~%" line)) stream)
  (force-output stream))

(defun read-line-octets (stream)
  "One LF-terminated UTF-8 line without the LF, or NIL at end of file."
  (let ((buf (make-array 64 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (loop for b = (read-byte stream nil nil)
          do (cond ((null b) (return (and (plusp (length buf)) (text buf))))
                   ((= b 10) (return (text buf)))
                   (t (vector-push-extend b buf))))))

(defun address-string (host)
  "A 4- or 16-octet address vector as text."
  (cond ((and (vectorp host) (= 4 (length host)))
         (format nil "~{~d~^.~}" (coerce host 'list)))
        ((and (vectorp host) (= 16 (length host)))
         (let ((groups (loop for i from 0 below 16 by 2
                             collect (+ (* 256 (aref host i)) (aref host (1+ i))))))
           (if (every #'zerop (butlast groups))
               (format nil "::~(~x~)" (car (last groups)))
               (format nil "~(~{~x~^:~}~)" groups))))
        (t (princ-to-string host))))

;;; This process.

(defun my-pid ()
  #+sbcl (sb-unix:unix-getpid)
  #+ccl (ccl::getpid)
  #+ecl (ext:getpid)
  #+abcl (java:jcall "pid" (java:jstatic "current" "java.lang.ProcessHandle"))
  #-(or sbcl ccl ecl abcl) nil)

(defun id-of (flag)
  "`id FLAG` as a string: -u, -g, -un, -gn."
  (string-trim '(#\Newline #\Space)
               (uiop:run-program (list "id" flag) :output :string)))

(defun version-of (name)
  (or (ignore-errors (asdf:component-version (asdf:find-system name))) "?"))

(defun lisp-line ()
  (format nil "~a ~a" (lisp-implementation-type) (lisp-implementation-version)))
