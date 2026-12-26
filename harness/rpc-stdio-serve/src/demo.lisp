(in-package #:harness-demos-rpc-stdio-serve)

;;; rpc-backend-stdio 0.6.0 (egao1980/rpc-backend-stdio#22): RPC-SERVE takes
;;; :DISPATCH. A server and a client talk over in-memory pipes
;;; (MAKE-STDIO-RPC-PAIR). "spawn" stands for lisp-mcp's repl-spawn (slow),
;;; "list" for repl-list (fast), "deep" recurses until the stack runs out.

(defun banner (title)
  (format t "~&~%======== ~a~%" title)
  (finish-output))

(defun now () (/ (get-internal-real-time) internal-time-units-per-second))

(defun deep (n)
  (declare (notinline deep))
  (1+ (deep (1+ n))))

(defun handler (method params)
  (declare (ignore params))
  (cond ((equal method "initialize") (sleep 0.2) "ready")
        ((equal method "spawn") (sleep 2) "image up")
        ((equal method "list") "1 connection")
        ((equal method "deep") (deep 0))
        ((equal method "broken") (error "no such table"))
        (t (error 'rpc:rpc-method-not-found))))

(defmacro with-server ((client &key (dispatch :reader)) &body body)
  "Serve HANDLER on a thread with RPC-SERVE :DISPATCH; \"initialize\" is a
barrier. CLIENT is the other end of the pipes; closing it is the server's EOF."
  (let ((server (gensym)) (thread (gensym))
        (s-in (gensym)) (s-out (gensym)) (c-in (gensym)) (c-out (gensym)))
    `(multiple-value-bind (,s-in ,c-out) (stdio:make-stdio-pipe)
       (multiple-value-bind (,c-in ,s-out) (stdio:make-stdio-pipe)
         (let* ((,server (stdio:make-stdio-rpc-transport :input ,s-in :output ,s-out
                                                         :barrier-methods '("initialize")))
                (,client (stdio:make-stdio-rpc-transport :input ,c-in :output ,c-out))
                (,thread (bt2:make-thread
                          (lambda () (rpc:backend-rpc-serve ,server #'handler :dispatch ,dispatch))
                          :name "demo server")))
           (unwind-protect (progn ,@body)
             (stdio:close-stdio-rpc-transport ,client)
             (bt2:join-thread ,thread)))))))

(defun spawn-then-list (client)
  "Start a slow spawn, then a fast list 0.1 s later; print when each answered."
  (let* ((start (now))
         (spawned nil)
         (slow (bt2:make-thread
                (lambda ()
                  (let ((r (rpc:rpc-call "spawn" nil :transport client :timeout 10)))
                    (setf spawned (list r (- (now) start)))))
                :name "demo spawn")))
    (sleep 0.1)
    (let ((r (rpc:rpc-call "list" nil :transport client :timeout 10)))
      (format t "  list  → ~s after ~,1f s~%" r (- (now) start)))
    (bt2:join-thread slow)
    (format t "  spawn → ~s after ~,1f s~%" (first spawned) (second spawned))
    (finish-output)))

(defun scene-reader ()
  (banner "1. :dispatch :reader (0.5.0 behaviour): one line at a time")
  (with-server (client :dispatch :reader)
    (spawn-then-list client)))

(defun scene-concurrent ()
  (banner "2. :dispatch :concurrent, initialize as a barrier")
  (with-server (client :dispatch :concurrent)
    (format t "  initialize → ~s~%" (rpc:rpc-call "initialize" nil :transport client :timeout 10))
    (spawn-then-list client)))

(defun call-or-skip (method client)
  "RPC-CALL METHOD; an RPC-ERROR offers the restart SKIP-REQUEST (→ :SKIPPED)."
  (restart-case (rpc:rpc-call method nil :transport client :timeout 30)
    (skip-request ()
      :report "Give up on this request."
      :skipped)))

(defun scene-stack-exhaustion ()
  (banner "3. A handler exhausts the stack (:concurrent)")
  (with-server (client :dispatch :concurrent)
    (let ((r (handler-bind ((rpc:rpc-error
                              (lambda (c)
                                (format t "  condition ~s, code ~a~%  message: ~a~%"
                                        (type-of c) (rpc:rpc-error-code c)
                                        (rpc:rpc-error-message c))
                                (format t "  restarts: ~{~a~^, ~}~%"
                                        (mapcar #'restart-name (compute-restarts c)))
                                (invoke-restart 'skip-request))))
               (call-or-skip "deep" client))))
      (format t "  deep  → ~s (restart SKIP-REQUEST)~%" r))
    (format t "  list  → ~s (the server goes on)~%"
            (rpc:rpc-call "list" nil :transport client :timeout 10))
    (finish-output)))

(defun call-outcome (client method &key (timeout 5))
  (handler-case (rpc:rpc-call method nil :transport client :timeout timeout)
    (rpc:rpc-timeout () :timeout)
    (rpc:rpc-transport-error () :disconnected)
    (rpc:rpc-error (condition) (rpc:rpc-error-code condition))))

(defun scene-transport-errors ()
  (banner "4. Distinguish a peer error from a timeout or disconnect")
  (with-server (client)
    (let ((code (call-outcome client "missing")))
      (assert (eql code rpc:+method-not-found+))
      (format t "  unknown method → ~D~%" code)))
  ;; With no server loop, the first call cannot receive a reply.
  (multiple-value-bind (server client) (stdio:make-stdio-rpc-pair)
    (unwind-protect
         (let ((silent (call-outcome client "list" :timeout 0.1)))
           (assert (eq silent :timeout))
           (format t "  silent peer → ~S~%" silent))
      (stdio:close-stdio-rpc-transport server)
      (stdio:close-stdio-rpc-transport client))
    (let ((closed (call-outcome client "list")))
      (assert (eq closed :disconnected))
      (format t "  closed transport → ~S~%" closed))))

(defun scene-lifecycle ()
  (banner "5. What the server and a gone peer report (0.9.0)")
  (multiple-value-bind (server client) (stdio:make-stdio-rpc-pair)
    (let ((thread (bt2:make-thread
                   (lambda () (rpc:backend-rpc-serve server #'handler))
                   :name "demo :reader server")))
      (unwind-protect
           (progn
             (assert (equal "1 connection" (call-outcome client "list")))
             (let ((refused (handler-case (rpc:rpc-call "ping" nil :transport server :timeout 5)
                              (rpc:rpc-error (c) (rpc:rpc-error-message c)))))
               (assert (stringp refused))
               (format t "  rpc-call from a :reader server → refused at once:~%    ~a~%" refused))
             (assert (equal "1 connection" (call-outcome client "list")))
             (format t "  the server still answers~%"))
        (stdio:close-stdio-rpc-transport client)
        (bt2:join-thread thread))))
  (multiple-value-bind (peer-in out) (stdio:make-stdio-pipe)
    (close peer-in)
    (let* ((client (stdio:make-stdio-rpc-transport :input (make-string-input-stream "") :output out))
           (outcome (handler-case (progn (rpc:rpc-notify "progress" nil :transport client) :sent)
                      (stdio:stdio-rpc-peer-closed () :peer-closed))))
      (assert (eq outcome :peer-closed))
      (format t "  rpc-notify to a gone peer → ~s~%" outcome)
      (stdio:close-stdio-rpc-transport client)))
  (format t "  a failing handler leaves a log line (method and id, never params):~%")
  (with-server (client)
    (call-outcome client "broken")))

(defun run-demos ()
  (format t "rpc-backend-stdio ~a~%" (asdf:component-version (asdf:find-system "rpc-backend-stdio")))
  (scene-reader)
  (scene-concurrent)
  (scene-stack-exhaustion)
  (scene-transport-errors)
  (scene-lifecycle)
  (banner "done")
  t)
