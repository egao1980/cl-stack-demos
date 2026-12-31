(in-package #:harness-demos-unix-sockets)

;;; Output, checks, timing, threads joined with a deadline, octet lines,
;;; the temporary directory (printed as <tmp>), file modes, child processes.

(defvar *tmp* nil "The demo's directory under /tmp, with a trailing slash.")

(defun replace-all (string old new)
  (with-output-to-string (o)
    (loop with start = 0
          for at = (search old string :start2 start)
          do (write-string string o :start start :end (or at (length string)))
             (if at
                 (progn (write-string new o) (setf start (+ at (length old))))
                 (return)))))

(defun scrub (string)
  "STRING with the demo directory as <tmp>/ and the home directory as ~."
  (let ((s string))
    (when *tmp*
      (setf s (replace-all s (concatenate 'string "/private" *tmp*) "<tmp>/"))
      (setf s (replace-all s *tmp* "<tmp>/")))
    (let ((home (namestring (user-homedir-pathname))))
      (setf s (replace-all s home "~/")))
    s))

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title "")
  (finish-output))

(defun section (title)
  (format t "~&~%-- ~a~%" (scrub title))
  (finish-output))

(defun note (fmt &rest args)
  (format t "~&  ~a~%" (scrub (format nil "~?" fmt args)))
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
  (format nil "~s: ~a" (type-of c) (substitute #\Space #\Newline (princ-to-string c))))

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
    (flet ((done () (text (coerce buf '(simple-array (unsigned-byte 8) (*))))))
      (loop for b = (read-byte stream nil nil)
            do (cond ((null b) (return (and (plusp (length buf)) (done))))
                     ((= b 10) (return (done)))
                     (t (vector-push-extend b buf)))))))

(defun echo-reply (line) (format nil "echo: ~a" line))

(defun echo-session (s)
  "Serve lines on S until end of file: each LINE gets \"echo: LINE\".
→ (values lines-read error-or-nil)."
  (let ((lines '()))
    (handler-case
        (loop for line = (read-line-octets s)
              while line
              do (push line lines)
                 (write-line-octets (echo-reply line) s))
      (error (e) (return-from echo-session (values (nreverse lines) e))))
    (values (nreverse lines) nil)))

;;; The temporary directory. /tmp keeps socket paths short: a macOS
;;; sun_path holds 104 octets, and $TMPDIR alone is about 50.

(defun call-with-tmp (fn)
  (let ((*tmp* (format nil "/tmp/uds-demo-~36r/" (random (expt 36 6) (make-random-state t)))))
    (ensure-directories-exist *tmp*)
    (unwind-protect (funcall fn)
      (uiop:delete-directory-tree (pathname *tmp*) :validate t :if-does-not-exist :ignore))))

(defun tmp-file (name) (concatenate 'string *tmp* name))

;;; Files: kind and permission bits through lstat(2), and stat(1)'s view.

(defun file-kind (path)
  "→ (values kind mode-bits inode), as lstat(2) sees PATH, with KIND :SOCKET, :FILE,
:DIRECTORY, :OTHER, or NIL when nothing is there."
  (multiple-value-bind (code out)
      (proc:run (list "stat" "-f" "%Mp%Lp %i %HT" path) :output :string :error-output :string :timeout 10)
    (if (zerop code)
        (multiple-value-bind (mode end) (parse-integer out :radix 8 :junk-allowed t)
          (multiple-value-bind (inode end) (parse-integer out :start end :junk-allowed t)
            (values (cond ((search "Socket" out :start2 end) :socket)
                          ((search "Regular File" out :start2 end) :file)
                          ((search "Directory" out :start2 end) :directory)
                          (t :other))
                    mode
                    inode)))
        nil)))

(defun file-inode (path) (nth-value 2 (file-kind path)))

(defun stat-line (path)
  "stat(1)'s mode string, owner and type for PATH."
  (multiple-value-bind (code out err)
      (proc:run (list "stat" "-f" "%Sp %Su:%Sg %HT" path) :output :string :error-output :string :timeout 10)
    (string-trim '(#\Newline #\Space) (if (zerop code) out err))))

(defun show-file (label path)
  (multiple-value-bind (kind bits) (file-kind path)
    (if kind
        (note "~a: ~a  kind ~s, mode #o~3,'0o  (stat: ~a)" label path kind bits (stat-line path))
        (note "~a: ~a  (nothing there)" label path))))

;;; This process and its children.

(defun my-pid () (sysinfo-protocol:current-pid))

(defun strerror (errno) (cffi:foreign-funcall "strerror" :int errno :string))

(defun id-of (flag)
  "`id -u` / `id -g` as an integer."
  (parse-integer (nth-value 1 (proc:run (list "id" flag) :output :string :timeout 10))))

(defun run-command (args &key (timeout 60))
  "→ (values exit-code stdout stderr)."
  (proc:run args :output :string :error-output :string :timeout timeout))

(defun openssl (&rest args)
  (multiple-value-bind (code out err) (run-command (cons "openssl" args) :timeout 30)
    (unless (zerop code)
      (error "openssl ~{~a~^ ~} failed (~d): ~a" args code err))
    (string-trim '(#\Newline #\Space) out)))

(defun version-of (name)
  (or (ignore-errors (asdf:component-version (asdf:find-system name))) "?"))
