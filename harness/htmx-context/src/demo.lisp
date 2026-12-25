(in-package #:harness-demos-htmx-context)

;;; rpc-backend-htmx 0.8.0 (#35): a per-app context.
;;;
;;; One handler table, written once, serves two workspaces. Each workspace is
;;; its own HTMX-APP over the same transport, with the workspace object as
;;; :CONTEXT. Handlers find their workspace with (RH:HTMX-CONTEXT): no global
;;; table, no binding around the app. That holds for the :call-stream writer
;;; too, which runs after the app returned.

(defstruct (workspace (:constructor make-workspace (name)))
  (name "" :type string)
  (jobs '() :type list))

(define-condition no-app-context (error)
  ((handler :initarg :handler :reader no-app-context-handler))
  (:report (lambda (c s)
             (format s "~A ran in an app with no :context" (no-app-context-handler c)))))

(defun current-workspace (handler)
  "The app's workspace. No :context → NO-APP-CONTEXT, with USE-VALUE to supply one."
  (or (rh:htmx-context)
      (restart-case (error 'no-app-context :handler handler)
        (use-value (workspace)
          :report "Use another workspace for this request."
          workspace))))

;;; Handlers: plain functions, one table.

(defun status (&key)
  (let ((ws (current-workspace 'status)))
    (format nil "~A: ~D job~:P (~{~A~^, ~})" (workspace-name ws)
            (length (workspace-jobs ws)) (reverse (workspace-jobs ws)))))

(defun enqueue (&key (job "build"))
  (push job (workspace-jobs (current-workspace 'enqueue)))
  nil)

(defun progress (stream &key)
  ;; Runs after HTMX-APP returned its streaming response.
  (let ((ws (current-workspace 'progress)))
    (dolist (job (reverse (workspace-jobs ws)))
      (rpc:rpc-send stream (cons "row" (format nil "~A: ~A done" (workspace-name ws) job))))))

(defun handlers ()
  (rh:make-htmx-handlers 'status '(enqueue :mode :notify) '(progress :mode :call-stream)))

(defun method-name (symbol)
  (format nil "~A::~A" (package-name (symbol-package symbol)) (symbol-name symbol)))

(defun client (transport app)
  (rh:make-htmx-client app :codec (rh:htmx-transport-codec transport)))

(defun call (client symbol &rest params)
  (let ((reply (rh:htmx-request client (method-name symbol) params
                                :http-method (if params :post :get))))
    (values (rh:htmx-reply-body reply) (rh:htmx-reply-status reply))))

(defun events (client symbol)
  (rh:htmx-reply-events
   (rh:htmx-request client (method-name symbol) nil :accept "text/event-stream")))

(defun section (title)
  (format t "~&~%== ~A~%" title))

(defun run-demos ()
  (let* ((transport (rh:make-htmx-transport :prefix "/app/"))
         (table (handlers))
         (alpha (make-workspace "alpha"))
         (beta (make-workspace "beta"))
         (a (client transport (rh:htmx-app transport table :context alpha)))
         (b (client transport (rh:htmx-app transport table :context beta))))
    (format t "~&rpc-backend-htmx ~A~%" (asdf:component-version (asdf:find-system "rpc-backend-htmx")))
    (format t "one transport, one handler table, two apps: :context alpha, :context beta~%")
    (format t "(htmx-context) outside a request: ~S~%" (rh:htmx-context))

    (section "1. :notify per app (POST, 204)")
    (dolist (step `((,a "compile") (,a "test") (,b "deploy")))
      (destructuring-bind (c job) step
        (multiple-value-bind (body code) (call c 'enqueue :job job)
          (declare (ignore body))
          (format t "~A enqueue ~A → ~D~%" (if (eq c a) "app A" "app B") job code))))
    (format t "alpha jobs ~S, beta jobs ~S (the same structs the apps were given)~%"
            (workspace-jobs alpha) (workspace-jobs beta))

    (section "2. :call-response")
    (format t "app A status → ~A~%" (call a 'status))
    (format t "app B status → ~A~%" (call b 'status))

    (section "3. :call-stream: the writer runs after the app returned")
    (format t "app A events → ~S~%" (events a 'progress))
    (format t "app B events → ~S~%" (events b 'progress))

    (section "4. JSON-RPC over the same table (jsonrpc-handler :context)")
    (let ((rpc (rh:jsonrpc-handler transport table :context beta)))
      (format t "status → ~S~%" (funcall rpc (method-name 'status) nil)))

    (section "5. Failure: an app with no :context")
    (let ((bare (client transport (rh:htmx-app transport table))))
      (multiple-value-bind (body code) (call bare 'status)
        (format t "no policy: status → ~D, body ~S~%" code body))
      (let ((guest (make-workspace "guest")))
        (handler-bind ((no-app-context
                         (lambda (c)
                           (format t "policy: ~A → use-value guest~%" c)
                           (use-value guest c))))
          ;; JSON-RPC runs the handler with no error boundary of its own, so
          ;; the caller's handler-bind sees the condition and picks the restart.
          (format t "status → ~S~%"
                  (funcall (rh:jsonrpc-handler transport table) (method-name 'status) nil)))))
    (format t "~&~%done~%")
    t))
