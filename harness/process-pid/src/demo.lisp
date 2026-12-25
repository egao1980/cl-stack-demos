(in-package #:harness-demos-process-pid)

;;;; process-protocol 0.18.0: SIGNAL-PID / PID-ALIVE-P (process-protocol#62)
;;;; stop a server this image holds no handle for, found through its pid
;;;; file (the collab-mcp `stop` case); RUN / LAUNCH refuse a misspelt
;;;; keyword (process-protocol#63).

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (format t "  ~:[MISMATCH~;ok      ~]  ~a~%" ok label)
  ok)

(defun section (title) (format t "~%== ~a~%" title))

(defun show (label value) (format t "  ~a~%    -> ~s~%" label value))

(defun start-server (pid-file &key ignore-term)
  "Start a background 'server' through sh, which writes its pid to PID-FILE and
exits: the server is no child of ours and we hold no handle for it."
  (proc:run (list "sh" "-c"
                  (format nil "~:[~;trap '' TERM; ~]sleep 60 >/dev/null 2>&1 & echo $! > '~a'"
                          ignore-term (namestring pid-file))))
  (parse-integer (uiop:read-file-line pid-file)))

(defun wait-gone (pid seconds)
  "Poll PID-ALIVE-P until PID is gone or SECONDS pass. -> T when gone."
  (loop repeat (* 10 seconds)
        unless (proc:pid-alive-p pid) return t
        do (sleep 0.1)))

(defun stop (pid)
  "TERM, wait 2 s, then KILL: the collab-mcp stop sequence. -> what it took."
  (cond
    ((not (proc:pid-alive-p pid)) :not-running)
    ((progn (proc:signal-pid pid :term) (wait-gone pid 2)) :term)
    ((progn (proc:signal-pid pid :kill) (wait-gone pid 2)) :kill)
    (t :still-running)))

(defun section-stop (dir)
  (section "Stop a server by its pid file")
  (let ((pid (start-server (merge-pathnames "server.pid" dir))))
    (show "pid from server.pid" pid)
    (check "pid-alive-p: the server runs" (eq t (proc:pid-alive-p pid)))
    (check "TERM stops it" (eq :term (stop pid)))
    (check "pid-alive-p: gone" (null (proc:pid-alive-p pid)))
    (check "signal-pid on the gone pid: NIL, not an error"
           (null (proc:signal-pid pid :term))))
  (let ((pid (start-server (merge-pathnames "stubborn.pid" dir) :ignore-term t)))
    (show "a server that ignores TERM" pid)
    (check "TERM is not enough, KILL stops it" (eq :kill (stop pid)))))

(defun section-failures (dir)
  (section "Failures")
  (let ((c (handler-case (proc:signal-pid 1 :cont)
             (proc:process-signal-error (c) c))))
    (show "signal-pid 1 :cont (launchd / init, another user)" (princ-to-string c))
    (check "another user's process: process-signal-error" (typep c 'proc:process-signal-error))
    (check "pid-alive-p 1 is still T" (eq t (proc:pid-alive-p 1))))
  (check "pid 0 is a type-error"
         (typep (handler-case (proc:signal-pid 0 :term) (error (c) c)) 'type-error))
  (let* ((pid (start-server (merge-pathnames "restart.pid" dir)))
         (sent (handler-bind ((proc:process-signal-error
                                (lambda (c) (show "unknown signal" (princ-to-string c))
                                  (use-value :term c))))
                 (proc:signal-pid pid :terminate))))
    (check "use-value :term on an unknown signal name: sent" (eq t sent))
    (check "and the server is gone" (wait-gone pid 2)))
  (let ((c (handler-case (proc:launch '("cat") :stdin :stream)
             (proc:process-error (c) c))))
    (show "launch '(\"cat\") :stdin :stream" (princ-to-string c))
    (check "a misspelt launch keyword is a process-error" (typep c 'proc:process-error))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (process-backend-uiop:use-uiop-process-backend)
  (format t "~a ~a on ~a, process-protocol ~a, process-backend-uiop ~a~%"
          (lisp-implementation-type) (lisp-implementation-version) (software-type)
          (asdf:component-version (asdf:find-system "process-protocol"))
          (asdf:component-version (asdf:find-system "process-backend-uiop")))
  (let ((dir (merge-pathnames (format nil "process-pid-demo-~d-~d/" (get-universal-time) (random 100000))
                              (uiop:temporary-directory))))
    (ensure-directories-exist dir)
    (unwind-protect (progn (section-stop dir) (section-failures dir))
      (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore)))
  (format t "~%~d checks, ~d mismatches~%" *checks* *mismatches*)
  (zerop *mismatches*))
