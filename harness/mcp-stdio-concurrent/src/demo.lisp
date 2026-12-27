(in-package #:harness-demos-mcp-stdio-concurrent)

;;; mcp-backend-stdio 0.4.0 (egao1980/mcp-backend-stdio#10): MCP-SERVE over
;;; stdio handles each request on a thread of its own. Server and client talk
;;; over rpc-backend-stdio's in-memory pipes; the server runs in a thread of
;;; its own, the client is mcp-backend-stdio's own client. Times are
;;; milliseconds since the section started. Every call has a timeout and the
;;; server thread is joined with a bound.

(defvar *checks* '() "(claim . ok) of every CHECK, newest first.")
(defvar *t0* 0)
(defvar *project* "unset" "A special a tool reads; see section 5.")

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun ms ()
  (round (* 1000 (- (get-internal-real-time) *t0*)) internal-time-units-per-second))

(defvar *print-lock* (bt2:make-lock :name "demo print"))

(defun say (fmt &rest args)
  (bt2:with-lock-held (*print-lock*)
    ;; bordeaux-threads 2 starts threads with standard IO syntax
    (let ((*print-readably* nil))
      (format t "  [~5d ms] ~?~%" (ms) fmt args))
    (finish-output)))

(defun check (claim ok)
  (bt2:with-lock-held (*print-lock*)
    (push (cons claim (and ok t)) *checks*)
    (format t "  ~:[FAIL~;ok~]  ~a~%" ok claim)
    (finish-output))
  ok)

(defun tool-text (result)
  (let ((content (and (hash-table-p result) (gethash "content" result))))
    (and (plusp (length content)) (gethash "text" (elt content 0)))))

(defun error-code (condition)
  (typecase condition
    (mcp:mcp-error (mcp:mcp-error-code condition))
    (rpc:rpc-error (rpc:rpc-error-code condition))))

;;; --- the server --------------------------------------------------------------

(defclass demo-server (mcp:mcp-server)
  ((stopped :initform '() :accessor stopped))
  (:documentation "STOPPED: (tool . how) of each tool that saw its cancel, newest first."))

(defmethod mcp:mcp-cancel :before ((server demo-server) &key request-id reason)
  (say "server: notifications/cancelled for ~a (~a), on thread ~s"
       request-id reason (bt2:thread-name (bt2:current-thread))))

(defun deep (n)
  (declare (optimize (debug 2)) (notinline deep))
  (1+ (deep (1+ n))))

(defun read-from-a-silent-peer (server)
  "A tool blocked in READ-BYTE: the request's own token ends the read."
  (ios:with-listener (listener "127.0.0.1" 0)
    (let* ((stream (ios:socket-connect "127.0.0.1" (ios:socket-listener-port listener)))
           (peer (ios:socket-accept listener :timeout 5)))
      (unwind-protect
           (handler-case (ios:with-io-cancel (mcp:*mcp-cancel-token*) (read-byte stream))
             (mcp:mcp-request-cancelled (c)
               (say "server: read (~a) ended: ~a" mcp:*mcp-request-id* c)
               (push (cons "read" c) (stopped server))
               (error c)))
        (close stream :abort t)
        (close peer :abort t)))))

(defun make-demo-server ()
  (let ((server (make-instance 'demo-server :name "demo" :version "0.1.0")))
    (flet ((tool (name description handler)
             (mcp:register-tool server (mcp:make-mcp-tool name :description description
                                                               :input-schema (mcp:json-object "type" "object")
                                                               :handler handler))))
      (tool "slow" "Works 2 s in 0.1 s steps, logging every 0.5 s; stops when cancelled."
            (lambda (args)
              (declare (ignore args))
              (let ((id mcp:*mcp-request-id*))
                (say "server: slow (~a) starts on thread ~s" id (bt2:thread-name (bt2:current-thread)))
                (dotimes (step 20 (progn (say "server: slow (~a) done" id) "slow: done"))
                  (when (mcp:mcp-request-cancelled-p)
                    (say "server: slow (~a) sees its cancel at step ~d and stops" id step)
                    (push (cons "slow" step) (stopped server))
                    (return (format nil "slow: cancelled at step ~d" step)))
                  (when (zerop (mod step 5))
                    (mcp:mcp-log server "info" (format nil "slow ~a: step ~d of 20" id step)))
                  (sleep 0.1)))))
      (tool "read" "Reads from a peer that never writes, with no timeout."
            (lambda (args) (declare (ignore args)) (read-from-a-silent-peer server)))
      (tool "fast" "Answers at once."
            (lambda (args) (declare (ignore args)) (say "server: fast runs") "fast: done"))
      (tool "deep" "Recurses until the control stack is exhausted."
            (lambda (args) (declare (ignore args)) (deep 0)))
      (tool "project" "Returns *PROJECT* as this handler thread sees it."
            (lambda (args) (declare (ignore args)) (princ-to-string *project*))))
    server))

;;; --- serving and connecting ----------------------------------------------------

(defun call-with-served-client (fn &rest serve-args)
  "Serve a fresh DEMO-SERVER over in-memory pipes (SERVE-ARGS go to MCP-SERVE),
connect a client, initialize (2025-11-25, so the client sends initialize and
notifications/initialized), call FN with the client and server, then close."
  (let ((backend (mcp-stdio:make-stdio-mcp-backend))
        (server (make-demo-server))
        (logs '()))
    (multiple-value-bind (s-in c-out) (stdio:make-stdio-pipe)
      (multiple-value-bind (c-in s-out) (stdio:make-stdio-pipe)
        (let* ((project *project*)
               (thread (bt2:make-thread
                        (lambda ()
                          (let ((*project* project))
                            (apply #'mcp:mcp-serve server :backend backend
                                                          :input s-in :output s-out serve-args)))
                        :name "demo server"))
               (client (mcp:mcp-connect :backend backend :input c-in :output c-out :era :legacy
                                        :log-handler (lambda (m)
                                                       (push (mcp:mcp-log-message-data m) logs)
                                                       (say "client: log ~a" (mcp:mcp-log-message-data m))))))
          (unwind-protect
               (progn
                 (mcp:mcp-initialize client)
                 (funcall fn client server))
            (mcp-stdio:close-stdio-mcp-client client)
            (let ((deadline (+ (get-internal-real-time) (* 5 internal-time-units-per-second))))
              (loop while (and (bt2:thread-alive-p thread) (< (get-internal-real-time) deadline))
                    do (sleep 0.02))
              (check "the server returned at the client's EOF" (not (bt2:thread-alive-p thread))))))))))

(defmacro with-served-client ((client server &rest serve-args) &body body)
  `(call-with-served-client (lambda (,client ,server) (declare (ignorable ,server)) ,@body) ,@serve-args))

(defun call-in-thread (client name &key (timeout 10))
  "Start tools/call NAME on a thread. → a function that joins it and returns
(values text ms-when-answered)."
  (let* ((text nil) (at nil)
         (thread (bt2:make-thread (lambda ()
                                    (setf text (tool-text (mcp:call-tool client name (mcp:json-object)
                                                                         :timeout timeout))
                                          at (ms)))
                                  :name (format nil "client ~a" name))))
    (lambda () (bt2:join-thread thread) (values text at))))

(defun fast-while-slow (client)
  "slow on a thread, then tools/list and fast from here. → (values fast-ms slow-ms)."
  (let ((slow (call-in-thread client "slow")))
    (sleep 0.2)
    (say "client: tools/list and fast while slow runs")
    (let ((names (map 'list #'mcp:mcp-tool-name (mcp:list-tools client :timeout 10))))
      (say "client: tools/list -> ~{~a~^ ~}" names))
    (let ((fast (tool-text (mcp:call-tool client "fast" (mcp:json-object) :timeout 10)))
          (fast-ms (ms)))
      (say "client: fast -> ~s" fast)
      (multiple-value-bind (slow-text slow-ms) (funcall slow)
        (say "client: slow -> ~s" slow-text)
        (values fast-ms slow-ms)))))

;;; --- the sections ----------------------------------------------------------------

(defun section-concurrent ()
  (banner "1. :dispatch :concurrent (the 0.4.0 default): fast answers while slow runs")
  (setf *t0* (get-internal-real-time))
  (with-served-client (client server)
    (multiple-value-bind (fast-ms slow-ms) (fast-while-slow client)
      (check (format nil "fast answered at ~d ms, before slow (~d ms)" fast-ms slow-ms)
             (< fast-ms 1000 slow-ms)))))

(defun section-reader ()
  (banner "2. :dispatch :reader (the 0.3 loop): fast waits for slow")
  (setf *t0* (get-internal-real-time))
  (with-served-client (client server :dispatch :reader)
    (multiple-value-bind (fast-ms slow-ms) (fast-while-slow client)
      (check (format nil "fast answered at ~d ms, after slow (~d ms)" fast-ms slow-ms)
             (and (>= fast-ms 1800) (<= slow-ms fast-ms))))))

(defun section-cancel ()
  (banner "3. A client timeout cancels the running call")
  (setf *t0* (get-internal-real-time))
  (with-served-client (client server)
    (loop for (tool claim) in '(("slow" "slow polled MCP-REQUEST-CANCELLED-P and stopped")
                                ("read" "the blocked READ-BYTE ended through *MCP-CANCEL-TOKEN*"))
          do (handler-case (mcp:call-tool client tool (mcp:json-object) :timeout 0.7)
               (mcp:mcp-timeout (c)
                 (say "client: ~a: ~a (code ~a, request ~a)"
                      (type-of c) (mcp:mcp-error-message c) (mcp:mcp-error-code c)
                      (mcp:mcp-timeout-request-id c))
                 (check claim
                        (loop repeat 100 thereis (assoc tool (stopped server) :test #'equal)
                              do (sleep 0.02))))))
    (check (format nil "tools still answer after the cancels: ~s"
                   (tool-text (mcp:call-tool client "fast" (mcp:json-object) :timeout 10)))
           t)))

(defun section-failure ()
  (banner "4. A tool that exhausts the stack: -32603, a restart, the server lives on")
  (setf *t0* (get-internal-real-time))
  (with-served-client (client server)
    (let ((result
            (handler-bind ((error (lambda (c)
                                    (say "client: ~a, code ~a: ~a" (type-of c) (error-code c)
                                         (let ((text (princ-to-string c)))
                                           (subseq text 0 (or (position #\Newline text) (length text)))))
                                    (check "the call failed with -32603" (eql -32603 (error-code c)))
                                    (say "client: restarts ~{~a~^, ~}"
                                         (remove-duplicates (mapcar #'restart-name (compute-restarts c)) :from-end t))
                                    (say "client: USE-VALUE with a fallback result")
                                    (mcp:invoke-use-value (mcp:json-object "content" (vector (mcp:json-object "type" "text" "text" "deep: unavailable")))
                                                          c))))
              (mcp:call-tool client "deep" (mcp:json-object) :timeout 20))))
      (check (format nil "USE-VALUE gave the call its value: ~s" (tool-text result))
             (equal "deep: unavailable" (tool-text result)))
      (check (format nil "the server still answers: ~s"
                     (tool-text (mcp:call-tool client "fast" (mcp:json-object) :timeout 10)))
             t))))

(defun section-bindings ()
  (banner "5. :bindings: specials the handler threads see")
  (setf *t0* (get-internal-real-time))
  (let ((*project* "cl-stack"))
    (with-served-client (client server)
      (let ((text (tool-text (mcp:call-tool client "project" (mcp:json-object) :timeout 10))))
        (say "client: project (no :bindings) -> ~s" text)
        (check "without :bindings a handler thread sees the global value" (equal text "unset"))))
    (with-served-client (client server :bindings '(*project*))
      (let ((text (tool-text (mcp:call-tool client "project" (mcp:json-object) :timeout 10))))
        (say "client: project (:bindings '(*project*)) -> ~s" text)
        (check "with :bindings it sees the serving thread's value" (equal text "cl-stack"))))))

(defun run-demos ()
  "Run every section. → T when every check passed."
  (setf *checks* '())
  (let ((*print-readably* nil))
    (section-concurrent)
    (section-reader)
    (section-cancel)
    (section-failure)
    (section-bindings)
    (banner "Versions")
    (dolist (system '("mcp-backend-stdio" "rpc-backend-stdio" "mcp-protocol" "rpc-protocol"))
      (format t "  ~a ~a~%" system (asdf:component-version (asdf:find-system system))))
    (let ((failed (count nil *checks* :key #'cdr)))
      (format t "~%~d checks, ~d failed~%" (length *checks*) failed)
      (zerop failed))))
