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

;;; 0.9.0 (#42): a POST from another origin is refused in every app.

(defun post-from (client label headers)
  "ENQUEUE as a browser on another page would post it."
  (let ((reply (rh:htmx-request client (method-name 'enqueue) '(:job "build")
                                :http-method :post
                                :headers (acons "host" "localhost:8080" headers))))
    (format t "~48A → ~D~@[ ~A~]~%" label (rh:htmx-reply-status reply)
            (rh:htmx-reply-body reply))))

(defun origin-section (table)
  (section "6. A POST from another origin (no :sessions, no :token)")
  (let* ((transport (rh:make-htmx-transport :prefix "/app/"))
         (open (rh:make-htmx-transport :prefix "/app/"
                                       :trusted-origins '("http://localhost:3000")))
         (workspace (make-workspace "gamma"))
         (app (client transport (rh:htmx-app transport table :context workspace)))
         (trusting (client open (rh:htmx-app open table :context workspace)))
         (own '(("sec-fetch-site" . "same-origin") ("origin" . "http://localhost:8080")))
         (evil '(("sec-fetch-site" . "cross-site") ("origin" . "https://evil.example")))
         (port '(("sec-fetch-site" . "same-site") ("origin" . "http://localhost:3000"))))
    (post-from app "own page" own)
    (post-from app "https://evil.example" evil)
    (post-from app "http://localhost:3000 (same site, other origin)" port)
    (post-from trusting "http://localhost:3000, in :trusted-origins" port)
    (post-from trusting "https://evil.example" evil)
    (format t "handler runs: ~D~%" (length (workspace-jobs workspace)))))

;;; A canvas page is stateless: the server does not know that a button was
;;; disabled or hidden. The handler checks for itself.

(defun can-publish-p (workspace)
  (and (workspace-jobs workspace) t))

(defun publish-button (&key)
  (canvas:el :button (list* :disabled (not (can-publish-p (current-workspace 'publish-button)))
                            (canvas:hx-post (canvas:canvas-link 'publish)))
             "Publish"))

(defun publish-unchecked (&key)
  "published")

(defun publish (&key)
  (unless (can-publish-p (current-workspace 'publish))
    (error 'rh:htmx-error :status 409 :message "Nothing to publish"))
  "published")

(defun disabled-section ()
  (section "7. Posting to the handler of a disabled button")
  (let* ((transport (rhc:make-canvas-htmx-transport :prefix "/app/"))
         (table (rh:make-htmx-handlers 'publish-button '(publish :methods (:post))
                                       '(publish-unchecked :methods (:post))))
         (app (client transport (rh:htmx-app transport table :context (make-workspace "empty")))))
    (format t "page: ~A~%" (call app 'publish-button))
    (dolist (handler '(publish-unchecked publish))
      (let ((reply (rh:htmx-request app (method-name handler) nil :http-method :post)))
        (format t "POST ~(~A~) → ~D ~A~%" handler (rh:htmx-reply-status reply)
                (rh:htmx-reply-body reply))))))

;;; 0.10.0 (#45): DNS rebinding. attacker.example was made to resolve to
;;; 127.0.0.1, so for the browser the page and this server are one origin.

(defvar *rebound-workspace*)

(defun rebound-from (client label method host)
  (let* ((before (length (workspace-jobs *rebound-workspace*)))
         (reply (rh:htmx-request client (method-name (if (eq method :post) 'enqueue 'status))
                                 (and (eq method :post) '(:job "build"))
                                 :http-method method
                                 :headers `(("host" . ,host)
                                            ("origin" . ,(concatenate 'string "http://" host))
                                            ("sec-fetch-site" . "same-origin")))))
    (format t "~32A ~4A Host ~22A → ~D ~A~A~%" label method host (rh:htmx-reply-status reply)
            (rh:htmx-reply-body reply)
            (if (> (length (workspace-jobs *rebound-workspace*)) before) "(the handler ran)" ""))))

(defun rebound-section (table)
  (section "8. A page whose name was rebound to 127.0.0.1 (no :token)")
  (let* ((*rebound-workspace* (make-workspace "delta"))
         (transport (rh:make-htmx-transport :prefix "/app/")))
    (flet ((app (&rest keys)
             (client transport (apply #'rh:htmx-app transport table
                                      :context *rebound-workspace* keys))))
      (rebound-from (app) "default" :get "attacker.example:8080")
      (rebound-from (app) "default" :post "attacker.example:8080")
      (rebound-from (app) "default" :post "localhost:8080")
      (rebound-from (app :allowed-hosts '("mini.local")) ":allowed-hosts (\"mini.local\")" :post
                    "mini.local:8080")
      (rebound-from (app :allowed-hosts '("mini.local")) ":allowed-hosts (\"mini.local\")" :post
                    "attacker.example:8080"))))

;;; 0.11.0 (#43): <img src="http://127.0.0.1:8080/app/..."> on any page.
(defun get-section (table)
  (section "10. A GET from another page")
  (let* ((workspace (make-workspace "epsilon"))
         (transport (rh:make-htmx-transport :prefix "/app/"))
         (app (client transport (rh:htmx-app transport table :context workspace))))
    (loop for (label symbol site mode)
            in '(("own page, hx-get" status "same-origin" "cors")
                 ("<img> on evil.example" status "cross-site" "no-cors")
                 ("fetch from port 3000" status "same-site" "cors")
                 ("a link on evil.example" status "cross-site" "navigate")
                 ("no Sec-Fetch headers (curl)" status nil nil)
                 ("own page, hx-get to :notify" enqueue "same-origin" "cors"))
          do (let ((reply (rh:htmx-request app (method-name symbol) nil
                                           :http-method :get
                                           :headers (append (and site `(("sec-fetch-site" . ,site)))
                                                            (and mode `(("sec-fetch-mode" . ,mode)))))))
               (format t "~28A GET ~(~7A~) → ~D ~A~%" label symbol (rh:htmx-reply-status reply)
                       (rh:htmx-reply-body reply))))
    (format t "jobs added: ~D~%" (length (workspace-jobs workspace)))))

;;; The rule is middleware-cross-origin's: it goes around any Clack app, and
;;; session-protocol's SESSION-HANDLER has it.

(defun plain-app (env)
  (declare (ignore env))
  (list 200 '(:content-type "text/plain") (list "the app ran")))

(defun page-post (fetch-site origin)
  "The Clack env of a POST to localhost:8080 from a page of ORIGIN."
  (let ((headers (make-hash-table :test 'equal)))
    (setf (gethash "host" headers) "localhost:8080"
          (gethash "origin" headers) origin
          (gethash "sec-fetch-site" headers) fetch-site)
    (list :request-method :post :path-info "/" :request-uri "/" :url-scheme "http"
          :server-name "localhost" :server-port 8080 :remote-addr "127.0.0.1"
          :headers headers)))

(defun middleware-section ()
  (section "9. The same rule around a plain Clack app")
  (loop for (label app)
          in (list (list "no middleware" #'plain-app)
                   (list "wrap-cross-origin"
                         (stack-middleware-cross-origin:wrap-cross-origin #'plain-app))
                   (list "session-handler"
                         (stack-middleware-clack:clack-app
                          (stack-middleware:make-handler
                           '(stack-session-middleware:session-handler
                             stack-middleware-clack:clack-handler)
                           :app #'plain-app))))
        do (loop for (from fetch-site origin)
                   in '(("own page" "same-origin" "http://localhost:8080")
                        ("port 3000" "same-site" "http://localhost:3000"))
                 do (let ((response (funcall app (page-post fetch-site origin))))
                      (format t "~18A POST from ~10A → ~D ~A~%" label from (first response)
                              (first (third response)))))))

;;; rpc-backend-htmx 0.12.0 and middleware-token-gate 0.2.0. A browser is started
;;; with the URL as an argument, and the process list shows arguments to others.

(defun visit (app path &key query cookie)
  "GET PATH of APP -> the status, the cookie the answer sets (or NIL)."
  (let ((headers (make-hash-table :test 'equal)))
    (setf (gethash "host" headers) "localhost:8080")
    (when cookie (setf (gethash "cookie" headers) cookie))
    (let* ((response (funcall app (list :request-method :get :path-info path :query-string query
                                        :request-uri (format nil "~A~@[?~A~]" path query) :url-scheme "http"
                                        :server-name "localhost" :server-port 8080 :remote-addr "127.0.0.1"
                                        :headers headers)))
           (set-cookie (getf (second response) :set-cookie))
           (set-cookie (if (consp set-cookie) (first set-cookie) set-cookie)))
      (values (first response)
              (when set-cookie (subseq set-cookie 0 (position #\; set-cookie)))))))

(defun one-time-url-section (table)
  (section "11. A one-time URL that somebody else read")
  (flet ((gated (lifetime)
           (let ((token (format nil "demo-~36,40,'0R" (random (expt 36 40)))))
             (values (rh:htmx-app (rh:make-htmx-transport
                                   :prefix "/app/" :token token :token-lifetime lifetime
                                   :on-token-replay (lambda () (format t "  the app is told: end the session~%")))
                                  table :context (make-workspace "zeta"))
                     (let ((url (rh:htmx-token-url "/" token)))
                       (subseq url (1+ (position #\? url)))))))
         (show (who status) (format t "~42A → ~D~%" who status)))
    (let ((path (format nil "/app/~A" (method-name 'status))))
      (multiple-value-bind (app query) (gated 60)
        (multiple-value-bind (status cookie) (visit app path :query query)
          (show "the browser opens the URL" status)
          (show "the browser, with its cookie" (visit app path :cookie cookie))
          (show "another program, same URL, no cookie" (visit app path :query query))
          (show "the browser, with its cookie" (visit app path :cookie cookie))))
      (multiple-value-bind (app query) (gated 1/10)
        (sleep 0.2)
        (show "another app: the URL after its lifetime" (visit app path :query query))))))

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
    (origin-section table)
    (disabled-section)
    (rebound-section table)
    (middleware-section)
    (get-section table)
    (one-time-url-section table)
    (format t "~&~%done~%")
    t))
