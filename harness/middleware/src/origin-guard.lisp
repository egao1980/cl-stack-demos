;;;; Section 12: middleware-cors 0.4.0.
;;;;   a) ORIGIN-GUARD-HANDLER / WRAP-ORIGIN-GUARD, the Host / Origin guard
;;;;      against DNS rebinding (middleware-cors#18), over real HTTP and in
;;;;      process (a client cannot forge every Host), with the policy-protocol
;;;;      decision, ORIGIN-GUARD-REFUSED and an option error with STORE-VALUE.
;;;;   b) rpc-backend-http 0.2.0 behind it: a cross-site "simple" POST is
;;;;      refused before the handler runs (rpc-backend-http#11).
;;;;   c) :CORS-CREDENTIALS with :CORS-ORIGINS :ALL is an option error now
;;;;      (middleware-cors#17); :ALL-WITH-CREDENTIALS opts in, never for null.

(in-package #:harness-demos-middleware)

(defvar *guarded-calls* 0 "Requests that reached the guarded app (server thread too).")

(defun guarded-hello (env)
  (declare (ignore env))
  (incf *guarded-calls*)
  (list 200 (list :content-type "text/plain") (list "hi")))

(defun guard-env (&key host origin (port *port*) (content-type nil))
  "A Clack env for POST /guard/ as a browser on another page would send it."
  (let ((h (make-hash-table :test 'equal)))
    (when host (setf (gethash "host" h) host))
    (when origin (setf (gethash "origin" h) origin))
    (when content-type (setf (gethash "content-type" h) content-type))
    (list* :request-method :post :path-info "/guard/" :url-scheme "http"
           :server-name "127.0.0.1" :server-port port :headers h
           :raw-body "{\"jsonrpc\":\"2.0\",\"method\":\"delete-everything\",\"id\":1}"
           (and content-type (list :content-type content-type)))))

(defparameter +guard-cases+
  ;; (label host origin expected why)
  '(("loopback, no Origin" :here nil 200 "curl, a script: no Origin")
    ("same-origin page" :here :here 200 "a page served by this server")
    ("cross-site page" :here "https://evil.example" 403 "Origin names another site")
    ("sandboxed frame" :here "null" 403 "null is never this server")
    ("other port" :here "http://127.0.0.1:9999" 403 "another origin on the same host")
    ("DNS rebinding" "evil.example:~d" "http://evil.example:~d" 403
     "Host and Origin agree, but neither is this server")
    ("look-alike host" "127.0.0.1" "http://127.0.0.1.evil.example" 403
     "exact names, no prefixes")
    ("no Host" nil nil 403 "HTTP/1.0 or a broken client")))

(defun guard-value (value)
  (cond ((eq value :here) (format nil "127.0.0.1:~d" *port*))
        ((and (stringp value) (search "~d" value)) (format nil value *port*))
        (t value)))

(defun guard-origin (value)
  (if (eq value :here) (format nil "http://127.0.0.1:~d" *port*) (guard-value value)))

(defun demo-origin-guard-cases ()
  (out "a) WRAP-ORIGIN-GUARD around a plain Clack app, mounted at /guard/:~%")
  (out "   (cors:wrap-origin-guard #'guarded-hello)   ; loopback names at the bound port~%~%")
  (setf (gethash "guard" *mounts*) (cors:wrap-origin-guard #'guarded-hello))
  (let ((app (gethash "guard" *mounts*)))
    (loop for (label host origin expected why) in +guard-cases+
          for host* = (guard-value host)
          for origin* = (guard-origin origin)
          do (let* ((before *guarded-calls*)
                    (over-http (and (eq host :here)
                                    (multiple-value-list
                                     (send :post "/guard/"
                                           (and origin* (list (cons "Origin" origin*)))))))
                    (status (if over-http
                                (first over-http)
                                (first (funcall app (guard-env :host host* :origin origin*)))))
                    (ran (/= before *guarded-calls*)))
               (out "  ~22a Host ~22a Origin ~32a -> ~d ~:[(app not run)~;(app ran)~]~%"
                    label (or host* "(none)") (or origin* "(none)") status ran)
               (out "  ~22a ~a; ~:[in process~;over HTTP~]~%" "" why over-http)
               (check status expected (format nil "guard ~a" label))
               (check ran (eql expected 200) (format nil "guard ~a: app runs only when allowed" label))))))

(defun demo-origin-guard-decision ()
  (out "~%   The decision is policy-protocol's (ORIGIN-GUARD-DECISION, POLICY-EXPLAIN):~%")
  (let* ((handler (mw:make-handler '(cors:origin-guard-handler mwc:clack-handler)
                                   :app #'guarded-hello
                                   :origin-guard-allowed-hosts '("api.example")))
         (request (make-instance 'mwc:clack-request
                                 :env (guard-env :host "evil.example:18473"
                                                 :origin "http://evil.example:18473")))
         (log '())
         (response (handler-bind ((cors:origin-guard-refused
                                    (lambda (c) (push (princ-to-string c) log))))
                     (mw:handle handler request)))
         (d (cors:origin-guard-decision handler request))
         (pd (cdr (assoc :host (cors:origin-guard-decision-policy-decisions d)))))
    (out "   handler: (origin-guard-handler clack-handler), :origin-guard-allowed-hosts (\"api.example\")~%")
    (out "   response: ~s~%" response)
    (out "   refusal ~s, reason ~s~%" (cors:origin-guard-decision-refusal d)
         (cors:origin-guard-decision-reason d))
    (out "   ORIGIN-GUARD-REFUSED, logged by a HANDLER-BIND around HANDLE:~%     ~a~%" (first log))
    (out "   POLICY-EXPLAIN of the host check:~%")
    (show-text (pp:policy-explain pd nil) :indent 5)
    (check (first response) 403 "guard decision status")
    (check (cors:origin-guard-decision-refusal d) :host "guard decision refusal")
    (check (pp:policy-rule-id (pp:decision-rule pd)) "host-not-allowed" "guard deciding rule")
    (check (and (first log) (search "host-not-allowed" (first log)) t) t "guard refusal names the rule")
    (check (first (mw:handle handler (make-instance 'mwc:clack-request
                                                    :env (guard-env :host "api.example:18473"))))
           200 "guard: a listed name passes")))

(defun demo-origin-guard-option-error ()
  (out "~%   A bad option: ORIGIN-GUARD-OPTION-ERROR at MAKE-HANDLER, restart STORE-VALUE:~%")
  (let* ((reported nil)
         (handler (handler-bind ((cors:origin-guard-option-error
                                   (lambda (c)
                                     (setf reported (princ-to-string c))
                                     (out "   signalled: ~a~%   restarts: ~{~a~^, ~}~%"
                                          c (restart-names c))
                                     (store-value '("api.example") c))))
                    (mw:make-handler '(cors:origin-guard-handler mwc:clack-handler)
                                     :app #'guarded-hello
                                     :origin-guard-allowed-hosts "api.example"))))
    (out "   stored: ~s~%" (cors:origin-guard-handler-allowed-hosts handler))
    (check (and reported (search "ORIGIN-GUARD-ALLOWED-HOSTS" reported) t) t
           "guard option error names the option")
    (check (cors:origin-guard-handler-allowed-hosts handler) '("api.example")
           "guard STORE-VALUE")))

(defun rpc-handler (method params)
  (declare (ignore params))
  (incf *guarded-calls*)
  (format nil "ran ~a" method))

(defun demo-rpc-behind-guard ()
  (out "~%b) rpc-backend-http ~a: MAKE-RPC-APP uses the guard, and wants application/json.~%"
       (version-of "rpc-backend-http"))
  (out "   A page can POST text/plain cross-site without a preflight; before 0.2.0 the~%")
  (out "   handler ran (rpc-backend-http#11). The guard runs first. Mounted at /rpc/, over HTTP:~%")
  (setf (gethash "rpc" *mounts*) (rpc-backend-http:make-rpc-app #'rpc-handler :path "/rpc/"))
  (let ((body "{\"jsonrpc\":\"2.0\",\"method\":\"delete-everything\",\"id\":1}"))
    (loop for (label headers expected) in
          (list (list "cross-site text/plain"
                      (list (cons "Content-Type" "text/plain") (cons "Origin" +evil+)) 403)
                (list "cross-site JSON"
                      (list (cons "Content-Type" "application/json") (cons "Origin" +evil+)) 403)
                (list "local text/plain" (list (cons "Content-Type" "text/plain")) 415)
                (list "local client JSON" (list (cons "Content-Type" "application/json")) 200))
          do (let* ((before *guarded-calls*)
                    (r (http:request :post (format nil "http://127.0.0.1:~d/rpc/" *port*)
                                     :headers headers :content body :timeout 10 :max-redirects 0))
                    (status (hp:response-status r))
                    (ran (/= before *guarded-calls*))
                    (text (let ((b (hp:response-body r))) (if (stringp b) b (map 'string #'code-char b)))))
               (out "  ~22a -> ~d ~:[(handler not run)~;(handler ran)~] ~a~%" label status ran
                    (string-trim '(#\Newline) text))
               (check status expected (format nil "rpc ~a" label))
               (check ran (eql expected 200) (format nil "rpc ~a: handler runs only when allowed" label))))))

(defun demo-credentials-all ()
  (out "~%c) :cors-credentials t with :cors-origins :all (middleware-cors#17):~%")
  (let* ((log '())
         (handler (handler-bind ((cors:cors-option-error
                                   (lambda (c)
                                     (push (princ-to-string c) log)
                                     (out "   signalled ~(~a~): ~a~%   restarts: ~{~a~^, ~}~%"
                                          (type-of c) c (restart-names c))
                                     (store-value (list +a+) c))))
                    (mw:make-handler '(cors:cors-handler mwc:clack-handler)
                                     :app (hello-app nil) :cors-credentials t))))
    (out "   STORE-VALUE (\"https://a.example\"): origins now ~s~%" (cors:cors-handler-origins handler))
    (check (length log) 1 "credentials + :all signals once")
    (check (cors:cors-handler-origins handler) (list +a+) "credentials STORE-VALUE"))
  (let* ((handler (mw:make-handler '(cors:cors-handler mwc:clack-handler)
                                   :app (hello-app nil)
                                   :cors-origins :all-with-credentials :cors-credentials t)))
    (dolist (origin (list +evil+ "null"))
      (let* ((response (mw:handle handler (clack-request :get "origin" origin)))
             (acao (getf (second response) :access-control-allow-origin)))
        (out "   :all-with-credentials, Origin ~22a -> Allow-Origin ~s~%" origin acao)
        (check acao (if (equal origin "null") nil origin)
               (format nil ":all-with-credentials ~a" origin))))))

(defun demo-origin-guard ()
  (section "12. middleware-cors 0.4.0: the Host / Origin guard, and credentials need listed origins"
    (out "A local server is reachable from every page the user opens. A page can POST to~%")
    (out "it, and with DNS rebinding (its own name resolving to 127.0.0.1) read the answer.~%")
    (out "ORIGIN-GUARD-HANDLER refuses (403) a request whose Host or Origin does not name~%")
    (out "the server: localhost, 127.0.0.1, [::1] at the bound port, plus :allowed-hosts.~%")
    (out "It moved here from mcp-backend-streamable-http 0.5.0 (middleware-cors#18).~%~%")
    (progn
      (setf *guarded-calls* 0)   ; global: the server threads count too
      (demo-origin-guard-cases)
      (demo-origin-guard-decision)
      (demo-origin-guard-option-error)
      (demo-rpc-behind-guard)
      (demo-credentials-all)
      (demo-ag-ui-guard))))
