;;;; harness-demos-a2a-callers: who is calling an A2A agent served over HTTP.
;;;;
;;;; rpc-backend-http 0.3.0 calls :AUTHENTICATE (Clack env -> principal or NIL)
;;;; once per request and binds RPC-PROTOCOL:*RPC-PRINCIPAL* around the handler;
;;;; a2a-protocol 0.5.0 SERVE-A2A runs each A2A call as that principal, so a task
;;;; is seen only by the caller that created it. a2a-backend-jsonrpc 0.3.0 does the
;;;; same in its own Clack app. The demo's authenticator maps a bearer token to a
;;;; name; the token itself never reaches the agent.

(in-package #:harness-demos-a2a-callers)

;;; Bookkeeping -----------------------------------------------------------------

(defvar *rpc-port* 18531)
(defvar *jsonrpc-port* 18532)
(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args) (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

;;; Authentication: bearer token -> principal name ------------------------------

(defparameter *tokens*
  '(("tok-alice-7f3a" . "alice")
    ("tok-bob-19c2" . "bob"))
  "The demo's token store. A real one would hash tokens; the agent sees names only.")

(defun bearer-token (env)
  (let ((value (gethash "authorization" (getf env :headers))))
    (and (stringp value)
         (> (length value) 7)
         (string-equal "Bearer " value :end2 7)
         (subseq value 7))))

(defun authenticate (env)
  "The principal for ENV's bearer token, or NIL (anonymous) without a known one."
  (cdr (assoc (bearer-token env) *tokens* :test #'equal)))

(defun auth-header (token)
  (and token (list (cons "Authorization" (format nil "Bearer ~a" token)))))

;;; The agent: every task waits for input, so it stays listed -----------------

(defun make-agent ()
  (let ((agent (a2a:make-a2a-agent
                :name "notes"
                :extended-card (a2a:make-agent-card :name "notes (members)")
                :handler (lambda (agent message task &key)
                           (declare (ignore agent message))
                           (setf (a2a:a2a-task-state task) :input-required)
                           task))))
    (setf (a2a:agent-card-capabilities (a2a:a2a-agent-card agent))
          '(:streaming t :push-notifications nil :extended-agent-card t))
    agent))

(defun send-params (text)
  (a2a:json-object "message" (a2a:encode-message (a2a:make-a2a-message :text text))))

;;; Client: http-backend-async on libuv, one loop per synchronous call ---------

(defmacro with-client (() &body body)
  `(let ((http-backend-async:*event-backend-maker*
           (lambda () (event-backend-libuv:make-libuv-backend)))
         (hp:*http-backend* (http-backend-async:make-async-backend)))
     ,@body))

(defun call (token method params)
  "One JSON-RPC call to SERVE-A2A as the holder of TOKEN (NIL: no credentials)."
  (with-client ()
    (rpc:rpc-call method params
                  :transport (rpc-http:make-http-rpc-transport
                              :url (format nil "http://127.0.0.1:~a/a2a" *rpc-port*)
                              :headers (auth-header token)))))

(defun listed-ids (token)
  (map 'list (lambda (task) (gethash "id" task))
       (gethash "tasks" (call token "ListTasks" (a2a:json-object)))))

(defun short (id)
  "The last 8 characters of a task id (UUIDv7: the start is the clock)."
  (subseq id (max 0 (- (length id) 8))))

(defun get-task-or-stand-in (token id)
  "GetTask; a USE-VALUE restart lets the caller's handler supply a stand-in."
  (restart-case (gethash "id" (call token "GetTask" (a2a:json-object "id" id)))
    (use-value (value)
      :report "Return a stand-in value instead of the task."
      value)))

(defun not-visible-handler (who)
  (lambda (c)
    (out "    ~a: ~s code ~a ~s -> restart USE-VALUE :not-visible~%"
         who (type-of c) (rpc:rpc-error-code c) (rpc:rpc-error-message c))
    (invoke-restart 'use-value :not-visible)))

;;; Sections --------------------------------------------------------------------

(defvar *ids* '())

(defun section-serve-a2a ()
  (section "1. serve-a2a over rpc-backend-http with :authenticate"
    (out "tokens: alice -> tok-alice-7f3a, bob -> tok-bob-19c2; the agent sees names only~%")
    (let ((a (gethash "id" (gethash "task" (call "tok-alice-7f3a" "SendMessage"
                                                 (send-params "alice: quarterly numbers")))))
          (b (gethash "id" (gethash "task" (call "tok-bob-19c2" "SendMessage"
                                                 (send-params "bob: travel plan")))))
          (n (gethash "id" (gethash "task" (call nil "SendMessage"
                                                 (send-params "anonymous: hello"))))))
      (setf *ids* (list :alice a :bob b :anonymous n))
      (out "created (id tails): alice ...~a, bob ...~a, anonymous ...~a~%"
           (short a) (short b) (short n))
      (dolist (who '(("alice" "tok-alice-7f3a" :alice) ("bob" "tok-bob-19c2" :bob)
                     ("no credentials" nil :anonymous) ("wrong token" "tok-guess" :anonymous)))
        (destructuring-bind (label token key) who
          (let ((ids (listed-ids token)))
            (out "ListTasks as ~15a -> ~{...~a~^, ~}~%" label (mapcar #'short ids))
            (check ids (list (getf *ids* key)) (format nil "ListTasks as ~a" label)))))
      (out "bob, then a caller with no credentials, ask for alice's task:~%")
      (handler-bind ((rpc:rpc-error (not-visible-handler "bob")))
        (check (get-task-or-stand-in "tok-bob-19c2" a) :not-visible "bob GetTask alice"))
      (handler-bind ((rpc:rpc-error (not-visible-handler "anonymous")))
        (check (get-task-or-stand-in nil a) :not-visible "anonymous GetTask alice"))
      (out "bob tries to cancel alice's task: ")
      (check (handler-case (progn (call "tok-bob-19c2" "CancelTask" (a2a:json-object "id" a))
                             :cancelled)
               (rpc:rpc-error (c) (out "~s code ~a~%" (type-of c) (rpc:rpc-error-code c))
                 :refused))
             :refused "bob CancelTask alice")
      (let ((task (call "tok-alice-7f3a" "GetTask" (a2a:json-object "id" a))))
        (out "alice reads her own task: ...~a state ~a~%"
             (short (gethash "id" task)) (gethash "state" (gethash "status" task)))
        (check (gethash "id" task) a "alice GetTask own"))
      (let ((task (call "tok-alice-7f3a" "CancelTask" (a2a:json-object "id" a))))
        (out "alice cancels it: state ~a~%" (gethash "state" (gethash "status" task)))
        (check (gethash "state" (gethash "status" task)) "TASK_STATE_CANCELED" "alice cancels"))
      (out "extended card as alice: ~s~%"
           (gethash "name" (call "tok-alice-7f3a" "GetExtendedAgentCard" (a2a:json-object))))
      (out "extended card without credentials: ")
      (check (handler-case (progn (call nil "GetExtendedAgentCard" (a2a:json-object)) :served)
               (rpc:rpc-error (c) (out "~s ~s~%" (type-of c) (rpc:rpc-error-message c)) :refused))
             :refused "anonymous extended card"))))

(defun section-jsonrpc-backend ()
  (section "3. a2a-backend-jsonrpc: make-a2a-app :authenticate, client GFs with :headers"
    (srv:with-server (s (a2a-jsonrpc:make-a2a-app (make-agent) :authenticate #'authenticate)
                        :host "127.0.0.1" :port *jsonrpc-port*)
      (sleep 0.2)
      (with-client ()
        (flet ((client (token)
                 (a2a-jsonrpc:make-jsonrpc-a2a-backend
                  :transport (a2a-jsonrpc:make-jsonrpc-a2a-transport
                              :url (format nil "http://127.0.0.1:~a/" *jsonrpc-port*)
                              :headers (auth-header token))))
               (ids (backend)
                 (map 'list (lambda (task) (gethash "id" task))
                      (gethash "tasks" (a2a:list-tasks backend)))))
          (let* ((alice (client "tok-alice-7f3a"))
                 (bob (client "tok-bob-19c2"))
                 (anon (client nil))
                 (a (a2a:a2a-task-id (a2a:send-message alice (a2a:make-a2a-message :text "alice: draft"))))
                 (b (a2a:a2a-task-id (a2a:send-message bob (a2a:make-a2a-message :text "bob: draft")))))
            (out "alice lists ~{...~a~^, ~}; bob lists ~{...~a~^, ~}; anonymous lists ~a task(s)~%"
                 (mapcar #'short (ids alice)) (mapcar #'short (ids bob)) (length (ids anon)))
            (check (ids alice) (list a) "jsonrpc alice list")
            (check (ids bob) (list b) "jsonrpc bob list")
            (check (ids anon) '() "jsonrpc anonymous list")
            (out "bob: (a2a:get-task bob <alice's id>) -> ")
            (check (handler-case (progn (a2a:get-task bob a) :visible)
                     (a2a:a2a-task-not-found (c)
                       (out "~s (code ~a)~%" (type-of c) (a2a:a2a-error-code c))
                       :not-found))
                   :not-found "jsonrpc bob get-task alice")))))))

(defun section-concurrent ()
  (section "2. alice and bob at once: 2 client threads x 10 send + list"
    (flet ((worker (token)
             (lambda ()
               (loop repeat 10
                     for id = (gethash "id" (gethash "task" (call token "SendMessage"
                                                               (send-params "burst"))))
                     collect id into mine
                     finally (return (list mine (listed-ids token)))))))
      (let* ((before-a (listed-ids "tok-alice-7f3a"))
             (before-b (listed-ids "tok-bob-19c2"))
             (ta (conc:make-thread (worker "tok-alice-7f3a") :name "alice client"))
             (tb (conc:make-thread (worker "tok-bob-19c2") :name "bob client")))
        (destructuring-bind ((made-a seen-a) (made-b seen-b))
            (list (conc:join-thread ta :timeout 60) (conc:join-thread tb :timeout 60))
          (out "alice made ~a, now lists ~a (~a before); bob made ~a, now lists ~a (~a before)~%"
               (length made-a) (length seen-a) (length before-a)
               (length made-b) (length seen-b) (length before-b))
          (check (sort (copy-list seen-a) #'string<)
                 (sort (append made-a (copy-list before-a)) #'string<) "alice sees exactly hers")
          (check (sort (copy-list seen-b) #'string<)
                 (sort (append made-b (copy-list before-b)) #'string<) "bob sees exactly his")
          (check (intersection seen-a seen-b :test #'equal) '() "no shared tasks"))))))

;;; gRPC: a2a-backend-grpc 0.3.0 over rpc-protocol-grpc 0.3.0 / grpc-backend-http2 0.6.0

(defvar *grpc-port* 18533)

(defun tls-file (name)
  (merge-pathnames (concatenate 'string "tls/" name)
                   (asdf:system-source-directory "harness-demos-a2a-callers")))

(defun grpc-authenticate (call)
  "The principal for the call's bearer token (gRPC metadata), or NIL."
  (let ((value (grpc:grpc-metadata-value (grpc:grpc-accept-stream-metadata call)
                                         "authorization")))
    (and (stringp value)
         (> (length value) 7)
         (string-equal "Bearer " value :end2 7)
         (cdr (assoc (subseq value 7) *tokens* :test #'equal)))))

(defun grpc-client (token)
  "An A2A client over gRPC on its own HTTP/2 client (http-backend-async on
libuv); TOKEN goes as authorization call metadata."
  ;; Global, not LET: the calls may run in other threads (section 4's workers).
  (setf http-backend-async:*event-backend-maker*
        (lambda () (event-backend-libuv:make-libuv-backend)))
  (http-backend-async:ensure-http2)
  (let ((http (http-backend-async:make-async-backend)))
    (a2a-grpc:make-grpc-a2a-backend
     :target (format nil "127.0.0.1:~a" *grpc-port*)
     :credentials :ssl
     :backend (grpc-backend-http2:make-http2-grpc-backend)
     :metadata (list* :http-backend http
                      ;; The demo's self-signed certificate: no verification.
                      :http-client (hp:make-http-client http :http-version :http/2 :verify nil)
                      (and token (list :authorization (format nil "Bearer ~a" token)))))))

(defun grpc-ids (backend)
  (map 'list (lambda (task) (gethash "id" task))
       (gethash "tasks" (a2a:list-tasks backend))))

(defun grpc-send (backend text)
  (a2a:a2a-task-id (a2a:send-message backend (a2a:make-a2a-message :text text))))

(defun grpc-get-or-stand-in (backend id)
  "GET-TASK's id. The A2A client offers USE-VALUE on its errors: a value the
caller's handler supplies comes back from GET-TASK in place of the task."
  (let ((task (a2a:get-task backend id)))
    (if (typep task 'a2a:a2a-task) (a2a:a2a-task-id task) task)))

(defun section-grpc ()
  (section "4. a2a-backend-grpc: serve-a2a over gRPC with :authenticate, client :metadata"
    (multiple-value-bind (stop server)
        (a2a:serve-a2a (make-agent)
                       :transport (a2a-grpc:grpc-a2a-listen
                                   :port *grpc-port*
                                   :backend (grpc-backend-http2:make-http2-grpc-backend)
                                   :credentials (list :ssl :cert (tls-file "cert.pem")
                                                      :key (tls-file "key.pem")))
                       :authenticate #'grpc-authenticate)
      (out "serving: serve-a2a on 127.0.0.1:~a (gRPC over TLS, grpc-backend-http2)~%"
           (grpc:grpc-server-port server))
      (unwind-protect
           (let* ((alice (grpc-client "tok-alice-7f3a"))
                  (bob (grpc-client "tok-bob-19c2"))
                  (anon (grpc-client nil))
                  (guess (grpc-client "tok-guess"))
                  (a (grpc-send alice "alice: quarterly numbers"))
                  (b (grpc-send bob "bob: travel plan"))
                  (n (grpc-send anon "anonymous: hello")))
             (out "created (id tails): alice ...~a, bob ...~a, anonymous ...~a~%"
                  (short a) (short b) (short n))
             (loop for (label backend expected) in (list (list "alice" alice a) (list "bob" bob b)
                                                         (list "no credentials" anon n)
                                                         (list "wrong token" guess n))
                   do (let ((ids (grpc-ids backend)))
                        (out "list-tasks as ~15a -> ~{...~a~^, ~}~%" label (mapcar #'short ids))
                        (check ids (list expected) (format nil "gRPC list-tasks as ~a" label))))
             (out "bob, then a caller with no credentials, ask for alice's task:~%")
             (flet ((not-visible (who)
                      (lambda (c)
                        (out "    ~a: ~s (code ~a) -> restart USE-VALUE :not-visible~%"
                             who (type-of c) (a2a:a2a-error-code c))
                        (invoke-restart 'use-value :not-visible))))
               (handler-bind ((a2a:a2a-task-not-found (not-visible "bob")))
                 (check (grpc-get-or-stand-in bob a) :not-visible "gRPC bob get-task alice"))
               (handler-bind ((a2a:a2a-task-not-found (not-visible "anonymous")))
                 (check (grpc-get-or-stand-in anon a) :not-visible "gRPC anonymous get-task alice")))
             (out "bob tries to cancel alice's task: ")
             (check (handler-case (progn (a2a:cancel-task bob a) :cancelled)
                      (a2a:a2a-task-not-found (c)
                        (out "~s (code ~a)~%" (type-of c) (a2a:a2a-error-code c))
                        :refused))
                    :refused "gRPC bob cancel-task alice")
             (check (a2a:a2a-task-id (a2a:get-task alice a)) a "gRPC alice get-task own")
             (let ((task (a2a:cancel-task alice a)))
               (out "alice reads and cancels her own: state ~a~%" (a2a:a2a-task-state task))
               (check (a2a:a2a-task-state task) :canceled "gRPC alice cancels"))
             (out "extended card as alice: ~s~%"
                  (a2a:agent-card-name (a2a:fetch-agent-card (grpc-client "tok-alice-7f3a") "")))
             (out "extended card without credentials: ")
             (check (handler-case (progn (a2a:fetch-agent-card (grpc-client nil) "") :served)
                      (a2a:a2a-error (c) (out "~s ~s~%" (type-of c) (a2a:a2a-error-message c))
                        :refused))
                    :refused "gRPC anonymous extended card")
             (out "alice and bob at once: 2 client threads x 5 send + list~%")
             (flet ((worker (token)
                      (lambda ()
                        (let* ((me (grpc-client token))
                               (mine (loop repeat 5 collect (grpc-send me "burst"))))
                          (list mine (grpc-ids me))))))
               (let* ((before-b (grpc-ids bob))
                      (ta (conc:make-thread (worker "tok-alice-7f3a") :name "alice gRPC client"))
                      (tb (conc:make-thread (worker "tok-bob-19c2") :name "bob gRPC client")))
                 (destructuring-bind ((made-a seen-a) (made-b seen-b))
                     (list (conc:join-thread ta :timeout 60) (conc:join-thread tb :timeout 60))
                   (out "alice made ~a, lists ~a; bob made ~a, lists ~a~%"
                        (length made-a) (length seen-a) (length made-b) (length seen-b))
                   (check (sort (copy-list seen-a) #'string<)
                          (sort (cons a (copy-list made-a)) #'string<) "gRPC alice sees exactly hers")
                   (check (sort (copy-list seen-b) #'string<)
                          (sort (append made-b (copy-list before-b)) #'string<)
                          "gRPC bob sees exactly his")
                   (check (intersection seen-a seen-b :test #'equal) '() "gRPC no shared tasks")))))
        (funcall stop)))))

;;; Entry -----------------------------------------------------------------------

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  ;; Soft-loaded HTTP content codings compile on first use: keep that out of the output.
  (let ((*compile-verbose* nil) (*compile-print* nil) (*load-verbose* nil))
    (out "a2a-protocol ~a, rpc-protocol ~a, rpc-backend-http ~a, a2a-backend-jsonrpc ~a~%"
         (version-of "a2a-protocol") (version-of "rpc-protocol")
         (version-of "rpc-backend-http") (version-of "a2a-backend-jsonrpc"))
    (out "http-server-backend-hunchentoot ~a, http-backend-async ~a on event-backend-libuv ~a (~a ~a)~%"
         (version-of "http-server-backend-hunchentoot") (version-of "http-backend-async")
         (version-of "event-backend-libuv")
         (lisp-implementation-type) (lisp-implementation-version))
    (out "a2a-backend-grpc ~a, rpc-protocol-grpc ~a, grpc-protocol ~a, grpc-backend-http2 ~a~%"
         (version-of "a2a-backend-grpc") (version-of "rpc-protocol-grpc")
         (version-of "grpc-protocol") (version-of "grpc-backend-http2"))
    (http-server-backend-hunchentoot:use-hunchentoot-backend)
    (let ((server (a2a:serve-a2a (make-agent)
                                 :transport (rpc-http:make-http-rpc-transport)
                                 :host "127.0.0.1" :port *rpc-port* :path "/a2a"
                                 :authenticate #'authenticate)))
      (out "serving: serve-a2a on 127.0.0.1:~a/a2a (Hunchentoot), loopback only~%" *rpc-port*)
      (sleep 0.2)
      (unwind-protect
           (progn
             (section-serve-a2a)
             (section-concurrent))
        (srv:stop server)))
    (progn (section-jsonrpc-backend) (section-grpc)))
  (banner "Summary")
  (out "~a checks, ~a mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
