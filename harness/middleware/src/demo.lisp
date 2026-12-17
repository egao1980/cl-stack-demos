;;;; harness-demos-middleware: middleware-cors 0.3.1's CORS mixin,
;;;; CORS-HANDLER (decisions on policy-protocol 0.4.1), on a real loopback server,
;;;; checked against the CORS protocol of the WHATWG Fetch Standard.
;;;;
;;;; Each CORS configuration is a handler composed with MAKE-HANDLER,
;;;; (cors-handler clack-handler), turned into a Clack app with CLACK-APP and
;;;; mounted under /<config>/ of one Hunchentoot server (http-server-protocol).
;;;; The requests go over 127.0.0.1 through http-backend-async on libuv. Section
;;;; 2 plays a browser: it builds the requests fetch() would send, and src/oracle.lisp
;;;; decides from the real response headers whether a browser lets the script
;;;; have the response.

(in-package #:harness-demos-middleware)

;;; Bookkeeping -----------------------------------------------------------------

(defvar *port* 18473)
(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defvar *app-calls* 0 "Requests that reached a terminal Clack app.")
(defvar *option-calls* 0 "Calls of the option functions of section 3.")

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

(defparameter +a+ "https://a.example")
(defparameter +b+ "https://b.example")
(defparameter +evil+ "https://evil.example")

;;; The apps behind the middleware --------------------------------------------------

(defun hello-app (&optional variant)
  "A Clack app answering 200 \"hi\". VARIANT :VARY sets its own Vary, :OWN-ACAO its
own Access-Control-Allow-Origin, :TOTAL the headers X-Total and X-Secret,
:STREAM answers with a Clack streaming response."
  (lambda (env)
    (declare (ignore env))
    (incf *app-calls*)
    (ecase variant
      ((nil) (list 200 (list :content-type "text/plain") (list "hi")))
      (:vary (list 200 (list :content-type "text/plain" :vary "Accept-Encoding") (list "hi")))
      (:total (list 200 (list :content-type "text/plain" :x-total "42" :x-secret "s3")
                    (list "hi")))
      (:own-acao (list 200 (list :content-type "text/plain"
                                 :access-control-allow-origin "https://app.example")
                       (list "hi")))
      (:stream (lambda (responder)
                 (let ((writer (funcall responder (list 200 (list :content-type "text/plain")))))
                   (funcall writer "streamed ")
                   (funcall writer "hi" :close t)))))))

(defun request-header (request name)
  "Header NAME (lowercase) of a CLACK-REQUEST, from the Clack env."
  (let ((table (getf (mwc:clack-request-env request) :headers)))
    (and (hash-table-p table) (values (gethash name table)))))

(defun trusted-origin-p (origin)
  "https://<lowercase letters>.trusted.example"
  (let ((prefix "https://") (suffix ".trusted.example"))
    (and (stringp origin)
         (> (length origin) (+ (length prefix) (length suffix)))
         (string= prefix origin :end2 (length prefix))
         (string= suffix origin :start2 (- (length origin) (length suffix)))
         (every #'lower-case-p (subseq origin (length prefix) (- (length origin) (length suffix)))))))

(defun trusted-origins (request)
  "An option function: the request's own origin when it is trusted, else none."
  (incf *option-calls*)
  (let ((origin (request-header request "origin")))
    (if (trusted-origin-p origin) (list origin) '())))

(defun tenant (request)
  (let ((query (getf (mwc:clack-request-env request) :query-string)))
    (cond ((equal query "tenant=a") :a)
          ((equal query "tenant=b") :b))))

(defun tenant-origins (request)
  "An option function: each tenant's own allow list (a configuration lookup)."
  (incf *option-calls*)
  (case (tenant request) (:a (list +a+)) (:b (list +b+)) (t '())))

(defun tenant-credentials (request)
  (incf *option-calls*)
  (eq (tenant request) :a))

;;; The CORS configurations: name, initargs, app variant, cache kind. The cache
;;; kind says what the spec's advice on HTTP caches asks of every response:
;;; :VARIES (Allow-Origin depends on Origin: Vary: Origin), :STAR (a static *:
;;; send it always), NIL (the app sets its own Allow-Origin; not checked).

;;; The :CORS-POLICY layer of section 5: written with DEFPOLICY, registered
;;; under its name; a handler names it with the symbol.
(pp:defpolicy demo-cors-layer ()
  (forbid :id "suspend-b" :action "origin" :resource "https://b.example"
          :feedback "Origin B is suspended (the demo's layer).")
  (permit :id "permit-c" :action "origin" :resource "https://c.example"))

(defparameter +configs+
  `(("default" () nil :varies)
    ("listed" (:cors-origins (,+a+ ,+b+)) nil :varies)
    ("one" (:cors-origins ,+a+) nil :varies)
    ("expose" (:cors-origins (,+a+ ,+b+) :cors-expose-headers ("X-Total")) :total :varies)
    ("preflight" (:cors-origins (,+a+ ,+b+) :cors-methods ("GET" "POST" "PUT")
                  :cors-allow-headers ("Content-Type" "X-Token") :cors-max-age 600)
     nil :varies)
    ("creds" (:cors-origins (,+a+ ,+b+) :cors-credentials t) nil :varies)
    ("creds-all" (:cors-origins :all-with-credentials :cors-credentials t) nil :varies)
    ("wildcard" (:cors-send-wildcard t) nil :star)
    ("wildcard-creds" (:cors-origins :all-with-credentials :cors-send-wildcard t :cors-credentials t) nil :varies)
    ("star" (:cors-methods ("*") :cors-allow-headers ("*") :cors-expose-headers ("*")
             :cors-send-wildcard t)
     :total :star)
    ("star-creds" (:cors-origins :all-with-credentials :cors-methods ("*") :cors-allow-headers ("*")
                   :cors-expose-headers ("*") :cors-credentials t)
     :total :varies)
    ("slash" (:cors-origins ("https://a.example/")) nil :varies)
    ("vary" (:cors-origins (,+a+ ,+b+)) :vary :varies)
    ("own-acao" (:cors-origins (,+a+ ,+b+)) :own-acao nil)
    ("pattern" (:cors-origins ,#'trusted-origins) nil :varies)
    ("put-only" (:cors-origins (,+a+) :cors-methods ("PUT")) nil :varies)
    ("layered" (:cors-origins (,+a+ ,+b+) :cors-policy demo-cors-layer) nil :varies)
    ("layer-star" (:cors-send-wildcard t :cors-policy demo-cors-layer) nil :varies)))

(defun config-cache-kind (name)
  (fourth (assoc name +configs+ :test #'string=)))

(defun cors-stack (initargs variant)
  "The handler of one configuration: (cors-handler clack-handler)."
  (apply #'mw:make-handler '(cors:cors-handler mwc:clack-handler)
         :app (hello-app variant) initargs))

(defvar *mounts* (make-hash-table :test 'equal) "First path segment → Clack app.")

(defun mount (name handler)
  (setf (gethash name *mounts*) (mwc:clack-app handler)))

(defun dispatch (env)
  "The server's Clack app: /<name>/… goes to the app mounted as NAME."
  (let* ((path (getf env :path-info))
         (end (position #\/ path :start 1))
         (app (gethash (subseq path 1 end) *mounts*)))
    (if app
        (funcall app env)
        (list 404 (list :content-type "text/plain") (list "no such mount")))))

;;; Requests over HTTP ---------------------------------------------------------------

(defun all-headers-of (response)
  "Every header of RESPONSE as an alist of (lowercase name . value), sorted. The
client joins a repeated header with \", \", as 2.2.2 \"get\" does."
  (let ((pairs '()))
    (maphash (lambda (name value) (push (cons (string-downcase name) value) pairs))
             (hp:response-headers response))
    (sort pairs #'string< :key #'car)))

(defun send (method path headers)
  "Send METHOD (keyword or string) to PATH on the loopback server with the
HEADERS alist. Returns (values status cors-headers body app-ran-p response all-headers)."
  (let* ((before *app-calls*)
         (method (if (stringp method) (intern (string-upcase method) :keyword) method))
         (r (http:request method (format nil "http://127.0.0.1:~d~a" *port* path)
                          :headers headers :timeout 10 :max-redirects 0))
         (body (hp:response-body r))
         (all (all-headers-of r)))
    (values (hp:response-status r)
            (remove-if-not #'cors-header-name-p all :key #'car)
            (if (stringp body) body (map 'string #'code-char body))
            (/= before *app-calls*)
            r
            all)))

(defun cors-header-name-p (name)
  (let ((name (string-downcase name)))
    (or (string= name "vary")
        (and (> (length name) 15) (string= "access-control-" name :end2 15)))))

(defun show-headers (headers &key (indent 14))
  (if headers
      (loop for (name . value) in headers
            do (out "~&~va~a: ~a~%" indent "" name value))
      (out "~&~va(no CORS headers)~%" indent "")))

(defun show-request (headers &key (label "request"))
  (out "~&    ~9a ~:[(no headers)~;~:*~{~a~^ | ~}~]~%" label
       (loop for (name . value) in headers collect (format nil "~a: ~a" name value))))

(defun show-policy-layer (layer &key (indent 4) (package :middleware-cors))
  "Print one policy-protocol POLICY: name, combining, named defaults, rules.
Rule forms print in PACKAGE, where they were written."
  (let ((*package* (find-package package))
        (defaults (pp:policy-defaults layer))
        (rules (pp:policy-rules layer)))
    (out "~&~valayer ~s: combining ~s, ~d named default~:p, ~d rule~:p~%" indent ""
         (pp:policy-name layer) (pp:policy-combining layer) (length defaults) (length rules))
    (when defaults
      (out "~va  named defaults (policy-defaults), tried in order:~%" indent "")
      (dolist (r defaults)
        (out "~va      ~a~%" indent "" (prin1-to-string (pp:policy-rule-form r)))))
    (out "~va  rules (policy-rules):~%" indent "")
    (loop for r in rules
          for n from 1
          do (out "~va    ~2d ~a~%" indent "" n (prin1-to-string (pp:policy-rule-form r))))))

;;; Section 1 ------------------------------------------------------------------------

(defun demo-configs ()
  (section "1. The CORS stacks on a loopback Hunchentoot server"
    (out "Each configuration is one handler, mounted under /<name>/hello:~%")
    (out "  (make-handler '(cors-handler clack-handler) :app #'hello-app <initargs>)~%")
    (out "The leftmost mixin is the outermost layer, so CORS-HANDLER's HANDLE :AROUND~%")
    (out "runs before the Clack app. A = ~a, B = ~a.~%~%" +a+ +b+)
    (loop for (name initargs variant) in +configs+
          do (mount name (cors-stack initargs variant))
             (out "/~a/hello~%    ~:[(defaults)~;~:*~{~a~^ ~}~]~%~@[    app: ~a~%~]"
                  name
                  (loop for (k v) on initargs by #'cddr
                        collect (format nil "~s ~a" k
                                        (cond ((functionp v) "#'trusted-origins")
                                              ((eq k :cors-policy) (format nil "'~(~a~)" v))
                                              (t (let ((*print-pretty* nil))
                                                   (prin1-to-string v))))))
                  (case variant
                    (:vary "sets its own Vary: Accept-Encoding")
                    (:total "sets X-Total: 42 and X-Secret: s3")
                    (:own-acao "sets its own Access-Control-Allow-Origin: https://app.example"))))
    (let ((handler (cors-stack '() nil)))
      (out "~%A default handler's options (the accessors):~%")
      (out "  origins ~s, methods ~s,~%  allow-headers ~s, expose-headers ~s, credentials ~s,~%  max-age ~s, send-wildcard ~s, policy ~s~%"
           (cors:cors-handler-origins handler) (cors:cors-handler-methods handler)
           (cors:cors-handler-allow-headers handler) (cors:cors-handler-expose-headers handler)
           (cors:cors-handler-credentials handler) (cors:cors-handler-max-age handler)
           (cors:cors-handler-send-wildcard handler) (cors:cors-handler-policy handler))
      (let* ((policy (cors:cors-policy handler (clack-request :get "origin" +a+)))
             (layers (pp:layered-policy-layers policy)))
        (out "  (cors-policy handler request): the policy each request is decided with, a~%")
        (out "  policy-protocol ~(~a~) of ~d layer~:p (layered-policy-layers), built from the options:~%"
             (type-of policy) (length layers))
        (dolist (layer layers) (show-policy-layer layer))
        (check (mapcar #'pp:policy-name layers) '("cors-options") "default handler: one layer, cors-options"))
      (let* ((policy (cors:cors-policy (config-handler "layered") (clack-request :get "origin" +a+)))
             (layers (pp:layered-policy-layers policy)))
        (out "  /layered/ adds its :cors-policy as an inner layer: ~(~a~), layers ~{~s~^ > ~}~%"
             (type-of policy) (mapcar #'pp:policy-name layers))
        (check (mapcar #'pp:policy-name layers) '("cors-options" "demo-cors-layer")
               "/layered/: options layer, then the demo layer"))
      (out "  the demo's :cors-policy layer (pp:defpolicy demo-cors-layer):~%")
      (show-policy-layer (pp:find-policy 'demo-cors-layer) :package :harness-demos-middleware)
      (out "  its class: anonymous, from MAKE-HANDLER; mixins ~{~a~^ > ~} > handler~%"
           (class-names handler)))))

;;; Section 2 ------------------------------------------------------------------------

(defparameter +issues+
  '((:vary "https://github.com/egao1980/middleware-cors/issues/3" :closed "0.2.0")
    (:method-case "https://github.com/egao1980/middleware-cors/issues/4" :closed "0.2.0")
    (:star "https://github.com/egao1980/middleware-cors/issues/5" :closed "0.2.0")
    (:bad-origin "https://github.com/egao1980/middleware-cors/issues/6" :closed "0.2.0")
    (:layer-static "https://github.com/egao1980/middleware-cors/issues/8" :closed "0.2.1")
    (:rebuild "https://github.com/egao1980/middleware-cors/issues/9" :closed "0.2.1")
    (:explain "https://github.com/egao1980/middleware-cors/issues/12" :closed "0.2.2")
    (:creds-all "https://github.com/egao1980/middleware-cors/issues/17" :closed "0.4.0"))
  "Departures filed on middleware-cors: key, URL, state, the version that fixed
it. A case with :FIXED names a closed one (it was a finding before that version
and must now come out as meant); a case with :ISSUE names an open one (its
finding is expected).")

(defun issue-url (key) (second (assoc key +issues+)))
(defun issue-fixed-in (key) (fourth (assoc key +issues+)))

(defparameter +cases+
  `(;; Simple requests: no preflight (4.1 step 12).
    (:id "get-default" :config "default" :origin ,+a+ :method "GET"
     :intent :allow :why "origins :all")
    (:id "get-listed" :config "listed" :origin ,+b+ :method "GET"
     :intent :allow :why "B is listed")
    (:id "get-refused" :config "listed" :origin ,+evil+ :method "GET"
     :intent :refuse :why "evil is not listed" :fixed :vary)
    (:id "post-text" :config "listed" :origin ,+a+ :method "POST"
     :headers (("Content-Type" . "text/plain;charset=UTF-8"))
     :intent :allow :why "POST and text/plain are safelisted: no preflight")
    (:id "get-safelisted-headers" :config "preflight" :origin ,+a+ :method "GET"
     :headers (("Accept" . "application/json") ("Accept-Language" . "en-GB,en;q=0.8")
               ("Content-Language" . "de"))
     :intent :allow :why "safelisted request-headers need no listing")
    (:id "get-one-origin" :config "one" :origin ,+a+ :method "GET"
     :intent :allow :why "A is the one origin")
    (:id "get-other-scheme" :config "one" :origin "http://a.example" :method "GET"
     :intent :refuse :why "http is another origin" :fixed :vary)
    (:id "get-other-port" :config "one" :origin "https://a.example:8443" :method "GET"
     :intent :refuse :why "port 8443 is another origin" :fixed :vary)
    (:id "get-slash-config" :config "slash" :origin ,+a+ :method "GET"
     :intent :refuse :why "the configured \"https://a.example/\" is no serialized origin"
     :fixed :vary)
    (:id "get-null" :config "listed" :origin "null" :method "GET"
     :intent :refuse :why "null is not listed" :fixed :vary)
    (:id "get-null-creds-all" :config "creds-all" :origin "null" :method "GET"
     :credentials :include
     :intent :refuse :why ":all-with-credentials never takes null (sandboxed frames, data: URLs)"
     :fixed :creds-all)
    (:id "get-expose" :config "expose" :origin ,+a+ :method "GET"
     :reads (("X-Total" . t) ("X-Secret" . nil) ("Content-Type" . t))
     :intent :allow :why "X-Total is exposed; X-Secret is not")
    (:id "put-expose" :config "expose" :origin ,+a+ :method "PUT"
     :reads (("X-Total" . t))
     :intent :allow :why "default methods; expose-headers on the actual response")
    ;; Preflights.
    (:id "preflight-ok" :config "preflight" :origin ,+a+ :method "PUT"
     :headers (("Content-Type" . "application/json") ("X-Token" . "t1"))
     :intent :allow :why "PUT, Content-Type and X-Token are listed")
    (:id "preflight-header-case" :config "preflight" :origin ,+a+ :method "PUT"
     :headers (("x-TOKEN" . "t1"))
     :intent :allow :why "header names match in any case")
    (:id "post-json" :config "listed" :origin ,+a+ :method "POST"
     :headers (("Content-Type" . "application/json"))
     :intent :allow :why "application/json is not safelisted: a preflight; allow-headers :all")
    (:id "preflight-bad-method" :config "preflight" :origin ,+a+ :method "DELETE"
     :intent :refuse :why "DELETE is not listed")
    (:id "preflight-bad-header" :config "preflight" :origin ,+a+ :method "POST"
     :headers (("X-Token" . "t1") ("X-Other" . "o"))
     :intent :refuse :why "X-Other is not listed")
    (:id "preflight-refused-origin" :config "preflight" :origin ,+evil+ :method "PUT"
     :intent :refuse :why "evil is not listed")
    (:id "preflight-patch" :config "default" :origin ,+a+ :method "PATCH"
     :intent :allow :why "PATCH is a default method")
    (:id "preflight-patch-lowercase" :config "default" :origin ,+a+ :method "patch"
     :intent :refuse :why "methods compare byte for byte: \"patch\" is not the listed \"PATCH\""
     :fixed :method-case)
    (:id "preflight-safelisted-method" :config "put-only" :origin ,+a+ :method "POST"
     :headers (("Content-Type" . "application/json"))
     :intent :allow :why "only PUT is listed; POST is CORS-safelisted and needs no listing")
    (:id "preflight-auth-all" :config "creds-all" :origin ,+a+ :method "GET"
     :headers (("Authorization" . "Bearer t")) :credentials :include
     :intent :allow :why "allow-headers :all echoes the names, Authorization too")
    ;; Credentials and wildcards.
    (:id "get-creds" :config "creds" :origin ,+a+ :method "GET" :credentials :include
     :intent :allow :why "A is listed, credentials on")
    (:id "get-creds-all" :config "creds-all" :origin ,+a+ :method "GET" :credentials :include
     :intent :allow :why "origins :all with credentials: the origin is echoed")
    (:id "get-wildcard" :config "wildcard" :origin ,+a+ :method "GET"
     :intent :allow :why "send-wildcard: *")
    (:id "get-wildcard-include" :config "wildcard" :origin ,+a+ :method "GET"
     :credentials :include
     :intent :refuse :why "credentials are off in this configuration")
    (:id "get-wildcard-creds" :config "wildcard-creds" :origin ,+a+ :method "GET"
     :credentials :include
     :intent :allow :why "credentials win over send-wildcard: the origin is echoed")
    (:id "preflight-star" :config "star" :origin ,+a+ :method "PUT"
     :headers (("X-Token" . "t1"))
     :intent :allow :why "\"*\" is the spec's wildcard without credentials (3.3.4)"
     :fixed :star)
    (:id "preflight-star-creds" :config "star-creds" :origin ,+a+ :method "PUT"
     :headers (("X-Token" . "t1")) :credentials :include
     :intent :refuse :why "with credentials \"*\" is a plain name (3.3.5)")
    (:id "preflight-star-creds-header" :config "star-creds" :origin ,+a+ :method "GET"
     :headers (("X-Token" . "t1")) :credentials :include
     :intent :refuse :why "with credentials an Allow-Headers \"*\" is a header named *, X-Token is not listed")
    (:id "preflight-star-auth" :config "star" :origin ,+a+ :method "GET"
     :headers (("Authorization" . "Bearer t"))
     :intent :refuse :why "\"*\" never covers Authorization (2.2.2)")
    (:id "get-star-expose" :config "star" :origin ,+a+ :method "GET"
     :reads (("X-Total" . t) ("X-Secret" . t))
     :intent :allow :why "expose \"*\" without credentials: every header")
    (:id "get-star-expose-creds" :config "star-creds" :origin ,+a+ :method "GET"
     :credentials :include :reads (("X-Total" . nil))
     :intent :allow :why "expose \"*\" with credentials names a header called \"*\"")
    ;; The app's own headers, option functions.
    (:id "get-vary" :config "vary" :origin ,+a+ :method "GET"
     :intent :allow :why "the app's Vary gets Origin added")
    (:id "get-own-acao" :config "own-acao" :origin ,+a+ :method "GET"
     :intent :refuse :why "the app's own Allow-Origin (app.example) is kept")
    (:id "get-pattern" :config "pattern" :origin "https://api.trusted.example" :method "GET"
     :intent :allow :why "the function trusts *.trusted.example")
    (:id "get-pattern-refused" :config "pattern" :origin "https://trusted.example.evil"
     :method "GET" :intent :refuse :why "not under .trusted.example" :fixed :vary)
    ;; Requests no browser's fetch() makes: the server-side rules only.
    (:id "options-no-acrm" :config "preflight" :raw t :method :options
     :headers (("Origin" . ,+a+)) :app-runs t
     :why "no Access-Control-Request-Method: not a preflight (3.3.2), the app answers")
    (:id "get-no-origin" :config "listed" :raw t :method :get :headers () :app-runs t
     :why "not a CORS request: the app's answer plus Vary: Origin" :fixed :vary)
    (:id "get-no-origin-wildcard" :config "wildcard" :raw t :method :get :headers () :app-runs t
     :why "a static * is to be sent on every response" :fixed :vary)
    (:id "two-origin-headers" :config "default" :raw t :method :get
     :headers (("Origin" . ,+a+) ("Origin" . ,+b+)) :app-runs t :no-acao t
     :why "RFC 6454 7.3: a browser never sends two Origin headers" :fixed :bad-origin)
    (:id "origin-list" :config "default" :raw t :method :get
     :headers (("Origin" . ,(format nil "~a ~a" +a+ +b+))) :app-runs t :no-acao t
     :why "RFC 6454 7.1 origin-list; Fetch never sends one" :fixed :bad-origin)
    (:id "origin-with-path" :config "default" :raw t :method :get
     :headers (("Origin" . "https://a.example/app")) :app-runs t :no-acao t
     :why "a path is no serialized origin: refused, never echoed"))
  "The cases of section 2: a fetch() call (origin, method, author headers,
credentials mode) or a raw request, the intent, and the issue when the case
shows a known departure.")

(defun show-server-rules (headers preflight-p kind)
  "Print the server-side rule failures and notes; return the failures."
  (let ((failures (server-rule-failures headers preflight-p kind)))
    (loop for (section text) in failures
          do (out "~&    server    ~a fails: ~a~%" section text))
    (loop for note in (server-notes headers preflight-p)
          do (out "~&    note      ~a~%" note))
    failures))

(defun run-fetch-case (case)
  "Play the browser for CASE. Returns (values allowed-p findings) where
FINDINGS lists strings."
  (destructuring-bind (&key config origin method headers (credentials :same-origin)
                         reads &allow-other-keys) case
    (let* ((path (format nil "/~a/hello" config))
           (method (normalize-method method))
           (kind (config-cache-kind config))
           (findings '()))
      (out "~&    fetch     ~a ~a from ~a~@[, headers ~{~a~^, ~}~], credentials ~(~a~)~%"
           method path origin (mapcar #'car headers) credentials)
      ;; 4.1 step 12: a preflight first?
      (when (needs-preflight-p method headers)
        (let ((pre (preflight-request-headers origin method headers)))
          (multiple-value-bind (status cors body app-ran-p response all)
              (send :options path pre)
            (declare (ignore cors body response))
            (show-request pre :label "preflight")
            (out "~&    answer    ~d, the app ~:[did not run~;ran~]~%" status app-ran-p)
            (show-headers (remove-if-not #'cors-header-name-p all :key #'car))
            (check app-ran-p nil (format nil "~a: a preflight never reaches the app" path))
            (dolist (f (show-server-rules all t kind)) (push (second f) findings))
            (multiple-value-bind (ok step reason)
                (cors-preflight-verdict origin method headers credentials status all)
              (unless ok
                (out "~&    oracle    a browser blocks this: ~a fails, ~a~%" step reason)
                (return-from run-fetch-case (values nil (nreverse findings))))
              (out "~&    oracle    preflight passes (~a): ~a~%" step reason)))))
      ;; The actual request: Origin plus the author's headers.
      (let ((request (cons (cons "Origin" origin) headers)))
        (multiple-value-bind (status cors body app-ran-p response all)
            (send method path request)
          (declare (ignore cors body response))
          (show-request request)
          (out "~&    answer    ~d, the app ~:[did not run~;ran~]~%" status app-ran-p)
          (show-headers (remove-if-not #'cors-header-name-p all :key #'car))
          (dolist (f (show-server-rules all nil kind)) (push (second f) findings))
          ;; HTTP fetch (4.4) step 4.4: the CORS check on the response.
          (multiple-value-bind (ok step reason) (cors-check origin credentials all)
            (if ok
                (out "~&    oracle    a browser allows this (~a: ~a)~%" step reason)
                (out "~&    oracle    a browser blocks this: ~a fails, ~a~%" step reason))
            (when ok
              (loop for (name . expected) in reads
                    for readable = (header-readable-p name credentials all)
                    do (out "~&    reads     ~a: ~:[hidden~;readable~]~%" name readable)
                       (unless (eq readable expected)
                         (push (format nil "~a is ~:[hidden~;readable~], meant ~:[hidden~;readable~]"
                                       name readable expected)
                               findings))))
            (values ok (nreverse findings))))))))

(defun run-raw-case (case)
  "Send CASE's raw request; check the server-side rules. Returns findings."
  (destructuring-bind (&key config method headers app-runs no-acao &allow-other-keys) case
    (let ((path (format nil "/~a/hello" config))
          (findings '()))
      (multiple-value-bind (status cors body app-ran-p response all) (send method path headers)
        (declare (ignore cors body response))
        (out "~&    raw       ~a ~a~%" method path)
        (show-request headers)
        (out "~&    answer    ~d, the app ~:[did not run~;ran~]~%" status app-ran-p)
        (show-headers (remove-if-not #'cors-header-name-p all :key #'car))
        (dolist (f (show-server-rules all nil (config-cache-kind config)))
          (push (second f) findings))
        (unless (eq app-ran-p app-runs)
          (push (format nil "the app ~:[did not run~;ran~]" app-ran-p) findings))
        (let ((acao (cdr (assoc "access-control-allow-origin" all :test #'string=))))
          (when (and no-acao acao)
            (push (format nil "a malformed Origin got Access-Control-Allow-Origin ~s" acao)
                  findings)))
        (nreverse findings)))))

(defun run-case (case n)
  "Run CASE (number N), print it and its result. Returns :MATCHED (as meant),
:FIXED (as meant, and a finding before its issue was closed), :KNOWN (a
finding on an open issue) or :UNEXPECTED (a mismatch: a new finding, a closed
issue's finding back, or an open issue's case without its finding)."
  (destructuring-bind (&key id config raw intent why issue fixed &allow-other-keys) case
    (out "~&~%~2d. ~a (/~a/)~%" n id config)
    (if raw
        (out "~&    expect    ~a~%" why)
        (out "~&    intent    ~:[refused~;allowed~]: ~a~%" (eq intent :allow) why))
    (let ((findings '()))
      (if raw
          (setf findings (run-raw-case case))
          (multiple-value-bind (allowed rule-findings) (run-fetch-case case)
            (setf findings rule-findings)
            (unless (eq allowed (eq intent :allow))
              (push (format nil "meant ~:[refused~;allowed~], a browser ~:[blocks~;allows~] it"
                            (eq intent :allow) allowed)
                    findings))))
      (incf *checks*)
      (cond ((and findings issue)
             (out "~&    => FINDING, open issue ~a (expected until it is fixed)~%~{~&       - ~a~%~}"
                  (issue-url issue) findings)
             :known)
            (findings
             (incf *mismatches*)
             (if fixed
                 (out "~&    !! FINDING AGAIN: ~a is closed~%~{~&       - ~a~%~}" (issue-url fixed) findings)
                 (out "~&    !! UNEXPECTED FINDING~%~{~&       - ~a~%~}" findings))
             :unexpected)
            (issue
             (incf *mismatches*)
             (out "~&    !! listed under open ~a, but no finding: fixed? update the demo~%"
                  (issue-url issue))
             :unexpected)
            (fixed
             (out "~&    => as meant (fixed in ~a: ~a)~%" (issue-fixed-in fixed) (issue-url fixed))
             :fixed)
            (t (out "~&    => as meant~%") :matched)))))

(defun run-cases (cases)
  "Run CASES; print the tally and, per issue, the cases it covers. Returns the
tally plist."
  (let ((results (loop for case in cases
                       for n from 1
                       collect (cons (getf case :id) (run-case case n)))))
    (flet ((count-of (kind) (count kind results :key #'cdr)))
      (out "~&~%~d cases: ~d as meant~[~:;~:* (~d of them on fixed issues)~], ~d finding~:p on open issues, ~d unexpected.~%"
           (length cases) (+ (count-of :matched) (count-of :fixed)) (count-of :fixed)
           (count-of :known) (count-of :unexpected))
      (loop for (key url state) in +issues+
            for ids = (loop for case in cases
                            when (or (eq (getf case :issue) key) (eq (getf case :fixed) key))
                              collect (format nil "~a (~(~a~))" (getf case :id)
                                              (cdr (assoc (getf case :id) results
                                                          :test #'string=))))
            when ids
              do (out "  ~a [~(~a~)]: ~{~a~^, ~}~%" url state ids))
      (list :matched (count-of :matched) :fixed (count-of :fixed)
            :known (count-of :known) :unexpected (count-of :unexpected)))))

(defun demo-cases ()
  (section "2. Real requests, checked against the Fetch Standard"
    (out "Each case is a fetch() call from a page at the given origin (or a raw request).~%")
    (out "The demo builds what a browser sends: a CORS-preflight first when 4.1 step 12~%")
    (out "asks for one (4.8 steps 1-5), then the request. src/oracle.lisp applies the~%")
    (out "spec's CORS-preflight fetch (4.8 step 7) and CORS check (4.10) to the real~%")
    (out "response headers. \"intent\" is what the configuration means to allow. A case~%")
    (out "where the verdict and the intent differ, or a server-side rule fails, is a~%")
    (out "finding. Spec: ~a (read 2026-12-05).~%" +fetch-url+)
    (out "On middleware-cors 0.1.0, 12 of these cases were findings (issues #3-#6, fixed~%")
    (out "in 0.2.0). They are marked and must come out as meant.~%")
    (run-cases +cases+)))

;;; Sections 3-5: the decision, the refusal signal, the policy layer -------------------

(defun clack-request (method &rest headers)
  "An in-process CLACK-REQUEST for METHOD /hello with HEADERS (lowercase names)."
  (make-instance 'mwc:clack-request :env (apply #'env method headers)))

(defun config-handler (name)
  "A fresh handler built like the configuration NAME of section 1."
  (destructuring-bind (initargs variant &rest more) (rest (assoc name +configs+ :test #'string=))
    (declare (ignore more))
    (cors-stack initargs variant)))

(defun show-text (text &key (indent 6))
  "Print TEXT line by line, indented."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil)
          while line do (out "~&~va~a~%" indent "" line))))

(defun show-decision (d)
  (out "~&    cors-decision: allowed-p ~s, refusal ~s, allow-origin ~s, vary-origin-p ~s,~%"
       (cors:cors-decision-allowed-p d) (cors:cors-decision-refusal d)
       (cors:cors-decision-allow-origin d) (cors:cors-decision-vary-origin-p d))
  (out "~&                   checks ~{~a~^, ~}~%"
       (loop for (check . pd) in (cors:cors-decision-policy-decisions d)
             collect (format nil "~(~a~) → ~s" check (pp:decision-effect pd)))))

(defun demo-explain ()
  (section "3. EXPLAIN-CORS: why a request is refused"
    (out "In process, on a handler built like /preflight/ (origins A and B, methods~%")
    (out "GET POST PUT, allow-headers Content-Type and X-Token). (cors-decision handler~%")
    (out "request) gives the decision with each check's policy-protocol decision;~%")
    (out "(explain-cors handler request) the text below, as the library returns it.~%")
    (out "Since 0.2.2 every refusal names a rule and says what is allowed; a header~%")
    (out "refusal names only the refused names, then a line \"Allowed request headers:~%")
    (out "...\" (~a). Two cases use /default/ and~%" (issue-url :explain))
    (out "/layered/ handlers, as their labels say.~%")
    (let ((handler (config-handler "preflight"))
          (default (config-handler "default"))
          (layered (config-handler "layered")))
      ;; label, handler, request, refusal, the rule id, text that must be in it,
      ;; text that must not be in it.
      (loop for (label h request refusal rule must must-not)
              in (list (list "a refused origin: GET from evil.example" handler
                             (clack-request :get "origin" +evil+) :origin "origin-not-allowed"
                             '("\"https://evil.example\"" "allowed origins (https://a.example, https://b.example)")
                             nil)
                       (list "a refused method: preflight DELETE from A" handler
                             (clack-request :options "origin" +a+
                                            "access-control-request-method" "DELETE")
                             :method "method-not-allowed"
                             '("\"DELETE\"" "allowed methods (GET, POST, PUT)") nil)
                       (list "a refused method: preflight PATCH from A" handler
                             (clack-request :options "origin" +a+
                                            "access-control-request-method" "PATCH")
                             :method "method-not-allowed" '("\"PATCH\"") nil)
                       (list "lowercase patch on /default/ (PATCH is listed)" default
                             (clack-request :options "origin" +a+
                                            "access-control-request-method" "patch")
                             :method "method-not-allowed"
                             '("\"patch\"" "PATCH, DELETE" "byte for byte") nil)
                       (list "a refused header: preflight PUT from A with X-Token, X-Other" handler
                             (clack-request :options "origin" +a+
                                            "access-control-request-method" "PUT"
                                            "access-control-request-headers" "x-token,x-other")
                             :headers "header-not-allowed"
                             '("header \"x-other\" (" "Allowed request headers: x-token.")
                             '("\"x-token\""))
                       (list "a layer refusal: GET from B on /layered/" layered
                             (clack-request :get "origin" +b+) :origin "suspend-b"
                             '("layer demo-cors-layer" "Origin B is suspended") nil)
                       (list "allowed: preflight PUT from A with X-Token" handler
                             (clack-request :options "origin" +a+
                                            "access-control-request-method" "PUT"
                                            "access-control-request-headers" "x-token")
                             nil nil '("allowed") nil))
            do (let ((d (cors:cors-decision h request))
                     (text (cors:explain-cors h request)))
                 (out "~&~%  ~a~%" label)
                 (show-decision d)
                 (out "~&    explain-cors:~%")
                 (show-text text)
                 (check (cors:cors-decision-refusal d) refusal (format nil "~a: refusal" label))
                 (when rule
                   (check (and (search (format nil "rule ~a" rule) text) t) t
                          (format nil "~a: names rule ~a" label rule)))
                 (dolist (s must)
                   (check (and (search s text) t) t (format nil "~a: says ~s" label s)))
                 (dolist (s must-not)
                   (check (search s (subseq text 0 (position #\Newline text))) nil
                          (format nil "~a: first line leaves out ~s" label s))))))))

(defvar *refusal-log* '() "Lines logged by section 4's handler (server thread).")

(defun logging-app (handler)
  "A Clack app for HANDLER whose HANDLER-BIND logs each CORS-REQUEST-REFUSED."
  (let ((app (mwc:clack-app handler)))
    (lambda (env)
      (handler-bind ((cors:cors-request-refused
                       (lambda (c)
                         (push (format nil "~a ~a: ~a"
                                       (getf env :request-method) (getf env :path-info)
                                       (cors:cors-refused-reason c))
                               *refusal-log*))))
        (funcall app env)))))

(defun demo-refused ()
  (section "4. CORS-REQUEST-REFUSED: logging refusals"
    (out "Each refused request with Origin SIGNALs CORS-REQUEST-REFUSED (a condition,~%")
    (out "not an error) before the answer. /logged/ is the /preflight/ configuration in~%")
    (out "a Clack app that wraps the call in a HANDLER-BIND; the handler logs the~%")
    (out "reason (CORS-REFUSED-REASON, 0.2.2: the first line of EXPLAIN-CORS) and~%")
    (out "returns, so the request goes on. Over HTTP:~%")
    (setf *refusal-log* '())
    (setf (gethash "logged" *mounts*) (logging-app (config-handler "preflight")))
    (loop for (method headers) in
          `((:get (("Origin" . ,+a+)))
            (:get (("Origin" . ,+evil+)))
            (:options (("Origin" . ,+a+) ("Access-Control-Request-Method" . "DELETE")))
            (:options (("Origin" . ,+a+) ("Access-Control-Request-Method" . "PUT")
                       ("Access-Control-Request-Headers" . "x-token,x-other")))
            (:get ()))
          do (multiple-value-bind (status cors) (send method "/logged/hello" headers)
               (show-request headers :label (format nil "~a" method))
               (out "~&    answer    ~d, ~:[no CORS headers~;~:*~{~a~^, ~}~]~%" status
                    (loop for (name . value) in cors collect (format nil "~a: ~a" name value)))))
    (out "~&~%The log (~d lines):~%~{  ~a~%~}" (length *refusal-log*) (reverse *refusal-log*))
    (check (length *refusal-log*) 3 "three refusals logged; the allowed and no-Origin ones are not")
    (check (loop for line in (reverse *refusal-log*)
                 collect (loop for rule in '("origin-not-allowed" "method-not-allowed"
                                             "header-not-allowed")
                               thereis (and (search (format nil "rule ~a" rule) line) rule)))
           '("origin-not-allowed" "method-not-allowed" "header-not-allowed")
           "each logged reason names its rule")
    (out "~%Unhandled, nothing happens: no handler is bound for the other mounts.~%")))

(defparameter +layer-cases+
  `((:id "layer-a" :config "layered" :origin ,+a+ :method "GET"
     :intent :allow :why "the options list A; the layer has no rule on A")
    (:id "layer-b" :config "layered" :origin ,+b+ :method "GET"
     :intent :refuse :why "the options list B; the layer forbids B")
    (:id "layer-b-preflight" :config "layered" :origin ,+b+ :method "PUT"
     :intent :refuse :why "the layer's forbid holds for preflights too")
    (:id "layer-c" :config "layered" :origin "https://c.example" :method "GET"
     :intent :refuse :why "the layer permits C; the options do not list C, and a layer permit cannot widen")
    (:id "layer-star-a" :config "layer-star" :origin ,+a+ :method "GET"
     :intent :allow :why "origins :all, send-wildcard, no credentials: * (decided per request, a layer is set)")
    (:id "layer-star-b-preflight" :config "layer-star" :origin ,+b+ :method "PUT"
     :intent :refuse :why "the layer forbids B; a preflight is decided by the policy")
    (:id "layer-star-b" :config "layer-star" :origin ,+b+ :method "GET"
     :intent :refuse :why "the layer forbids B: no Allow-Origin, and Vary: Origin (a layer turns off the static *)"
     :fixed :layer-static))
  "Section 5's cases, run like section 2's.")

(defun demo-layer ()
  (section "5. A :CORS-POLICY layer only tightens"
    (out ":cors-policy 'demo-cors-layer names the DEFPOLICY shown in section 1: a forbid on~%")
    (out "origin B and a permit on origin C. CORS-POLICY adds it as an INNER layer of~%")
    (out "a policy-protocol LAYERED-POLICY under the options layer: its forbid refuses,~%")
    (out "its permits change nothing. /layered/ lists A and B; /layer-star/ is origins~%")
    (out ":all with send-wildcard. Since 0.2.1 a layer turns off the static *: each~%")
    (out "request is decided by the policy, a refused origin gets no Allow-Origin, and~%")
    (out "every response that is not a preflight answer gets Vary: Origin (~a).~%"
         (issue-url :layer-static))
    (out "The oracle judges each case.~%")
    (let ((handler (config-handler "layered")))
      (out "~%(cors-policy handler request) → ~(~a~), layers ~{~s~^ > ~}~%"
           (type-of (cors:cors-policy handler (clack-request :get "origin" +b+)))
           (mapcar #'pp:policy-name
                   (pp:layered-policy-layers (cors:cors-policy handler (clack-request :get "origin" +b+))))))
    (run-cases +layer-cases+)
    (out "~%#8 in process: on /layer-star/, GET from B.~%")
    (let* ((handler (config-handler "layer-star"))
           (d (cors:cors-decision handler (clack-request :get "origin" +b+))))
      (show-decision d)
      (check (list (cors:cors-decision-allowed-p d) (cors:cors-decision-refusal d)
                   (cors:cors-decision-allow-origin d) (cors:cors-decision-vary-origin-p d))
             '(nil :origin nil t) "#8: refused, no Allow-Origin, Vary: Origin"))
    (demo-rebuild)))

(defun demo-rebuild ()
  "#9: an option list changed in place between two requests; the decision follows."
  (out "~%#9: an option list changed in place (fixed in ~a: ~a).~%"
       (issue-fixed-in :rebuild) (issue-url :rebuild))
  (out "/inplace/ is built with :cors-origins ORIGINS, a list holding A. Between two~%")
  (out "GETs from B, (nconc origins (list B)) adds B to that same list. The handler~%")
  (out "keeps a copy of the key it built the policy for, sees the change, and rebuilds.~%")
  (let ((origins (list +a+)))
    (mount "inplace" (cors-stack (list :cors-origins origins) nil))
    (flet ((get-b (label)
             (multiple-value-bind (status cors) (send :get "/inplace/hello" `(("Origin" . ,+b+)))
               (let ((acao (cdr (assoc "access-control-allow-origin" cors :test #'string=))))
                 (out "  ~a origins ~s: GET from B → ~d, ~:[no CORS headers~;~:*~{~a~^, ~}~]~%"
                      label origins status
                      (loop for (name . value) in cors collect (format nil "~a: ~a" name value)))
                 acao))))
      (check (get-b "before:") nil "#9: B refused before the change")
      (nconc origins (list +b+))
      (check (get-b "after: ") +b+ "#9: B allowed after the change in place"))))

;;; Section 6: one options policy, :FORBID-OVERRIDES, scoped named defaults -----------

(defun options-layer (name)
  "The options layer (\"cors-options\") of configuration NAME."
  (first (pp:layered-policy-layers
          (cors:cors-policy (config-handler name) (clack-request :get "origin" +a+)))))

(defun rule-id (rule) (and rule (pp:policy-rule-id rule)))

(defun check-decision (d)
  "The policy-protocol decision of D's refused check, else of its last check."
  (let ((decisions (cors:cors-decision-policy-decisions d)))
    (cdr (if (cors:cors-decision-refusal d)
             (assoc (cors:cors-decision-refusal d) decisions)
             (car (last decisions))))))

(defun show-policy-decision (pd)
  (out "~&    decision-effect ~s, decision-rule ~a, decision-default-p ~s, layer ~s~%"
       (pp:decision-effect pd) (rule-id (pp:decision-rule pd)) (pp:decision-default-p pd)
       (and (pp:decision-layer pd) (pp:policy-name (pp:decision-layer pd))))
  (out "~&    decision-feedback ~s~%" (pp:decision-feedback pd))
  (out "~&    policy-explain:~%")
  (show-text (pp:policy-explain pd) :indent 6)
  (out "~&    policy-proof-text:~%")
  (show-text (or (pp:policy-proof-text pd) "(none)") :indent 6))

(defparameter +defaults+ '(("origin" "origin-not-allowed") ("method" "method-not-allowed")
                           ("header" "header-not-allowed"))
  "The options layer's named defaults: action, id.")

(defun demo-defaults ()
  "6b: each named default decides its own action, and only it."
  (out "~%b) The three named defaults, each deciding its own action. In process, on a~%")
  (out "handler built like /preflight/; the policy-protocol decision of the refused check:~%")
  (let ((handler (config-handler "preflight")))
    (loop for (label request action id)
            in (list (list "GET from evil.example" (clack-request :get "origin" +evil+)
                           "origin" "origin-not-allowed")
                     (list "preflight DELETE from A"
                           (clack-request :options "origin" +a+
                                          "access-control-request-method" "DELETE")
                           "method" "method-not-allowed")
                     (list "preflight PUT from A with X-Token, X-Other"
                           (clack-request :options "origin" +a+
                                          "access-control-request-method" "PUT"
                                          "access-control-request-headers" "x-token,x-other")
                           "header" "header-not-allowed"))
          do (let* ((d (cors:cors-decision handler request))
                    (pd (check-decision d)))
               (out "~&~%  ~a (action ~s):~%" label action)
               (show-policy-decision pd)
               (check (list (pp:decision-effect pd) (rule-id (pp:decision-rule pd))
                            (pp:decision-default-p pd))
                      (list :forbid id t) (format nil "~a: decided by the default ~a" label id))
               (check (and (search id (pp:policy-explain pd)) (search "default" (pp:policy-explain pd)) t)
                      t (format nil "~a: policy-explain names the default" label))
               (check (and (pp:policy-proof-text pd) (search id (pp:policy-proof-text pd)) t)
                      t (format nil "~a: the proof names the default" label))
               (let ((others (loop for (nil other) in +defaults+
                                   unless (string= other id)
                                     collect (cons other (pp:policy-why-not-reason
                                                          (pp:decision-why-not pd other))))))
                 (out "~&    decision-why-not of the other defaults: ~{~a ~s~^, ~}~%"
                      (loop for (o . r) in others collect o collect r))
                 (check (mapcar #'cdr others) '(:action :action)
                        (format nil "~a: the other defaults never fire (:action)" label))))))
  (out "~%  A permit names its own rule: preflight PUT from A with X-Token.~%")
  (let* ((d (cors:cors-decision (config-handler "preflight")
                                (clack-request :options "origin" +a+
                                               "access-control-request-method" "PUT"
                                               "access-control-request-headers" "x-token")))
         (ids (loop for (check . pd) in (cors:cors-decision-policy-decisions d)
                    collect (list check (pp:decision-effect pd) (rule-id (pp:decision-rule pd))
                                  (pp:decision-default-p pd)))))
    (loop for (check effect id default-p) in ids
          do (out "    ~(~8a~) ~s by ~a, default-p ~s~%" check effect id default-p))
    (check (mapcar #'third ids) '("origin-0" "method-2" "header-1") "the permits name their rules")))

(defun demo-hard-forbids ()
  "6c: a hard forbid beats a permit that matches too (:FORBID-OVERRIDES)."
  (out "~%c) A hard forbid beats a permit that matches the same request (:forbid-overrides).~%")
  (out "trace-applicable-rules lists every rule of the layer that applied:~%")
  (loop for (name request rule permit)
          in (list (list "star" (clack-request :options "origin" +a+
                                               "access-control-request-method" "GET"
                                               "access-control-request-headers" "authorization")
                         "header-any-authorization" "header-any")
                   (list "default" (clack-request :get "origin" "https://a.example/app")
                         "origin-malformed" "origin-any"))
        do (let* ((d (cors:cors-decision (config-handler name) request))
                  (pd (check-decision d))
                  (trace (first (pp:decision-trace pd)))
                  (applied (mapcar #'rule-id (pp:trace-applicable-rules trace))))
             (out "~&  /~a/ ~a~@[, headers ~a~]:~%    refusal ~s, decision-rule ~a, rules that applied: ~{~a~^, ~}~%"
                  name (cors:cors-decision-origin d)
                  (request-header request "access-control-request-headers")
                  (cors:cors-decision-refusal d) (rule-id (pp:decision-rule pd)) applied)
             (check (rule-id (pp:decision-rule pd)) rule (format nil "/~a/: ~a decides" name rule))
             (check (and (member permit applied :test #'equal) t) t
                    (format nil "/~a/: the permit ~a applied too" name permit)))))

(defun demo-exact ()
  "6d: option values match exactly; a glob is policy-protocol's pattern."
  (out "~%d) Option values match as (:exact ...) patterns: * ? \\ are plain characters.~%")
  (out "A handler with :cors-allow-headers (\"X-*\") gets this permit:~%")
  (let* ((handler (cors-stack '(:cors-origins ("https://a.example") :cors-allow-headers ("X-*")) nil))
         (layer (first (pp:layered-policy-layers
                        (cors:cors-policy handler (clack-request :get "origin" +a+)))))
         (permit (find "header-0" (pp:policy-rules layer) :key #'pp:policy-rule-id :test #'equal)))
    (let ((*package* (find-package :middleware-cors)))
      (out "    ~a~%" (prin1-to-string (pp:policy-rule-form permit))))
    (check (pp:policy-rule-resource permit) '(:exact "x-*") "the option value is an (:exact ...) pattern"
           :test #'equalp)
    (loop for name in '("x-token" "x-*")
          for expected in '(nil t)
          do (let* ((request (clack-request :options "origin" +a+
                                            "access-control-request-method" "PUT"
                                            "access-control-request-headers" name))
                    (d (cors:cors-decision handler request))
                    (pd (check-decision d)))
               (out "  preflight PUT with ~a: allowed-p ~s, ~s by ~a~%" name
                    (cors:cors-decision-allowed-p d) (pp:decision-effect pd)
                    (rule-id (pp:decision-rule pd)))
               (check (cors:cors-decision-allowed-p d) expected (format nil "X-* option, header ~a" name)))))
  (out "The same value as a glob, in a policy written by hand (policy-protocol):~%")
  (let ((glob (pp:make-policy :name "glob" :rules '((permit :id "x-glob" :action "header" :resource "x-*"))))
        (exact (pp:make-policy :name "exact"
                               :rules '((permit :id "x-exact" :action "header" :resource (:exact "x-*"))))))
    (loop for name in '("x-token" "x-*")
          do (let ((g (pp:evaluate-policy glob (list :action "header" :resources (list name))))
                   (e (pp:evaluate-policy exact (list :action "header" :resources (list name)))))
               (out "  header ~8a glob \"x-*\" → ~12s (:exact \"x-*\") → ~s~%" name
                    (pp:decision-effect g) (pp:decision-effect e))
               (check (list (pp:decision-effect g) (pp:decision-effect e))
                      (if (string= name "x-*") '(:permit :permit) '(:permit :no-decision))
                      (format nil "glob vs exact on ~a" name))))))

(defun demo-one-policy ()
  (section "6. One options policy: :FORBID-OVERRIDES and named defaults per action (0.3.1)"
    (out "0.3.0 (middleware-cors PR #14) put the options back on :FORBID-OVERRIDES; 0.3.1~%")
    (out "(PR #16) makes them one policy, \"cors-options\", with a named default forbid per~%")
    (out "action: origin-not-allowed, method-not-allowed, header-not-allowed. Each is scoped~%")
    (out "to its action with :for-action (policy-protocol 0.4.0, PR #11): when no rule~%")
    (out "decides a request of that action, its default does, and it never fires for~%")
    (out "another action. A default is not one of policy-rules; policy-defaults lists them.~%")
    (out "~%a) The options layer of /preflight/ and of /star/ (an option of :all has no default):~%")
    (let ((preflight (options-layer "preflight"))
          (star (options-layer "star")))
      (show-policy-layer preflight)
      (check (list (pp:policy-name preflight) (pp:policy-combining preflight)
                   (mapcar (lambda (r) (list (pp:policy-rule-action r) (pp:policy-rule-id r)))
                           (pp:policy-defaults preflight)))
             (list "cors-options" :forbid-overrides
                   (mapcar (lambda (d) (list (first d) (second d))) +defaults+))
             "/preflight/: one :forbid-overrides policy, three scoped defaults")
      (show-policy-layer star)
      (check (mapcar #'pp:policy-rule-id (pp:policy-defaults star))
             '("method-not-allowed" "header-not-allowed") "/star/: no origin default for :all"))
    (demo-defaults)
    (demo-hard-forbids)
    (demo-exact)
    (out "~%e) Every case again, output hidden: sections 2 and 5, run once more over HTTP.~%")
    (out "On 0.2.2 all 51 came out as meant (its committed run), so a verdict as meant~%")
    (out "here is a verdict unchanged since 0.2.2. The oracle compares each verdict to~%")
    (out "its intent (raw cases: the server-side rules).~%")
    (let* ((cases (append +cases+ +layer-cases+))
           (results (let ((*standard-output* (make-broadcast-stream)))
                      (loop for case in cases for n from 1 collect (run-case case n))))
           (meant (count-if (lambda (r) (member r '(:matched :fixed))) results)))
      (loop for case in cases
            for r in results
            for i from 0
            do (out "~:[~;~%~]  ~28a ~8a"
                    (zerop (mod i 2)) (getf case :id)
                    (cond ((not (member r '(:matched :fixed))) (format nil "!! ~(~a~)" r))
                          ((getf case :raw) "rules ok")
                          ((eq (getf case :intent) :allow) "allowed")
                          (t "refused"))))
      (out "~%~%~d cases: ~d as meant, ~d not.~%" (length cases) meant (- (length cases) meant))
      (check meant (length cases) "every verdict matches its intent on 0.3.1"))))

;;; Section 7 ------------------------------------------------------------------------

(defun demo-functions ()
  (section "7. Option values that are functions of the request"
    (out "Any option may be a function of the CLACK-REQUEST. Here :cors-origins and~%")
    (out ":cors-credentials look the tenant up in the query string (an allow list~%")
    (out "from configuration), mounted at /tenant/hello. *OPTION-CALLS* counts the calls.~%")
    (mount "tenant" (cors-stack (list :cors-origins #'tenant-origins
                                      :cors-credentials #'tenant-credentials)
                                nil))
    (loop for (query origin) in `(("tenant=a" ,+a+) ("tenant=b" ,+a+) ("tenant=b" ,+b+)
                                  ("tenant=c" ,+a+) ("tenant=a" nil))
          do (progn
               (setf *option-calls* 0)   ; global: the server thread counts
               (multiple-value-bind (status headers)
                   (send :get (format nil "/tenant/hello?~a" query)
                         (and origin (list (cons "Origin" origin))))
                 (out "~&~%GET /tenant/hello?~a, Origin ~a → ~d, option calls ~d~%"
                      query (or origin "(none)") status *option-calls*)
                 (show-headers headers :indent 4)
                 (unless origin
                   (check *option-calls* 0 "no Origin: no option function runs")))))))

(defun env (method &rest headers)
  "A Clack env for METHOD /hello with HEADERS (lowercase names, values)."
  (let ((table (make-hash-table :test 'equal)))
    (loop for (name value) on headers by #'cddr do (setf (gethash name table) value))
    (list :request-method method :script-name "" :path-info "/hello" :query-string nil
          :server-name "127.0.0.1" :server-port *port* :remote-addr "127.0.0.1"
          :headers table)))

;;; Section 8 ------------------------------------------------------------------------

(defun restart-names (condition)
  (remove-duplicates (mapcar #'restart-name (compute-restarts condition)) :from-end t))

(defun preflight-request (&optional (origin +a+))
  (clack-request :options "origin" origin "access-control-request-method" "GET"))

(defun demo-option-errors ()
  (section "8. Bad option values signal CORS-OPTION-ERROR"
    (out "CORS-OPTION-ERROR is a TYPE-ERROR that names the option. Its report and~%")
    (out "slots, for plain values refused at MAKE-INSTANCE:~%")
    (loop for initargs in '((:cors-max-age -1) (:cors-max-age "600") (:cors-origins 42)
                            (:cors-origins ("https://a.example" :b)) (:cors-methods "GET")
                            (:cors-allow-headers :some) (:cors-expose-headers ("X-Total" 7))
                            (:cors-policy 42))
          do (handler-case
                 (progn (cors-stack initargs nil)
                        (incf *checks*) (incf *mismatches*)
                        (out "  !! ~s was accepted~%" initargs))
               (cors:cors-option-error (c)
                 (incf *checks*)
                 (let ((*print-pretty* nil))
                   (out "~&  ~s~%    report  ~a~%    option ~s, datum ~s, expected-type ~s~%"
                        initargs c (cors:cors-option-error-option c)
                        (type-error-datum c) (type-error-expected-type c))
                   (check (cors:cors-option-error-option c) (first initargs)
                          "the option is named")))))

    (out "~%A circular list is of the wrong type too: an option error, no hang.~%")
    (let ((methods (list "GET" "PUT")))
      (setf (cdr (last methods)) methods)
      (handler-case (progn (cors-stack (list :cors-methods methods) nil)
                           (incf *checks*) (incf *mismatches*)
                           (out "  !! accepted~%"))
        (cors:cors-option-error (c)
          (check (cors:cors-option-error-option c) :cors-methods "circular list")
          (out "  :cors-methods #1=(\"GET\" \"PUT\" . #1#)~%    report  ~a~%" c))))

    (out "~%STORE-VALUE at MAKE-INSTANCE: a HANDLER-BIND stores a good value; the new~%")
    (out "value is checked again and MAKE-INSTANCE goes on.~%")
    (let ((h (handler-bind ((cors:cors-option-error
                              (lambda (c)
                                (out "  signalled: ~a~%  restarts: ~s~%" c (restart-names c))
                                (out "  invoking (store-value 600)~%")
                                (store-value 600 c))))
               (cors-stack '(:cors-max-age "600") nil))))
      (out "  built; (cors-handler-max-age h) → ~s; a preflight answers Access-Control-Max-Age ~s~%"
           (cors:cors-handler-max-age h)
           (getf (second (mw:handle h (preflight-request))) :access-control-max-age))
      (check (cors:cors-handler-max-age h) 600 "store-value"))

    (out "~%(:cors-origins nil) is an empty list of origins, valid: every origin refused.~%")
    (out "  GET with Origin A → ~s~%"
         (second (mw:handle (cors-stack '(:cors-origins ()) nil) (clack-request :get "origin" +a+))))

    (out "~%A function's value is checked when a request with Origin is handled.~%")
    (out "The handler: (:cors-max-age (lambda (request) \"600\")), a string.~%")
    (let ((bad (cors-stack (list :cors-max-age (constantly "600")) nil)))
      (mount "bad" bad)
      (out "~%a) USE-VALUE for this request: a HANDLER-BIND gives 600 instead.~%")
      (let ((r (handler-bind ((cors:cors-option-error
                                (lambda (c)
                                  (out "   signalled: ~a~%   function-p ~s, restarts ~s~%"
                                       c (cors:cors-option-error-function-p c) (restart-names c))
                                  (out "   invoking (use-value 600)~%")
                                  (use-value 600 c))))
                 (mw:handle bad (preflight-request)))))
        (out "   preflight → ~d ~s~%" (first r) (second r))
        (check (getf (second r) :access-control-max-age) "600" "use-value"))
      (out "   The next request calls the function again (use-value is per request):~%")
      (handler-case (progn (mw:handle bad (preflight-request))
                           (incf *checks*) (incf *mismatches*)
                           (out "   !! no error~%"))
        (cors:cors-option-error (c)
          (incf *checks*)
          (out "   → ~a~%" c)))
      (out "~%b) Every option value is read per request, so a simple GET signals it too:~%")
      (handler-case (progn (mw:handle bad (clack-request :get "origin" +a+))
                           (out "   GET → no error~%"))
        (cors:cors-option-error (c) (out "   GET → ~a~%" c)))
      (out "~%c) Over HTTP with nothing to catch it: the error leaves the middleware and~%")
      (out "   Clack's Hunchentoot handler answers 500. It prints the error on stderr,~%")
      (out "   the next lines (no newline at its end):~%")
      (finish-output)
      (multiple-value-bind (status headers body)
          (send :options "/bad/hello" `(("Origin" . ,+a+) ("Access-Control-Request-Method" . "GET")))
        (finish-output *error-output*)
        (out "~%   OPTIONS /bad/hello (preflight) → ~d ~s, CORS headers ~s~%" status body headers)
        (check status 500 "bad option over HTTP")))

    (out "~%d) ERROR-HANDLER (middleware-protocol) outside CORS-HANDLER maps the error to a response.~%")
    (out "   (make-handler '(error-handler cors-handler clack-handler)~%")
    (out "                 :error-type 'cors-option-error :error-function (lambda (request c) …))~%")
    (let ((seen '()))
      (mount "mapped" (mw:make-handler '(mw:error-handler cors:cors-handler mwc:clack-handler)
                                       :app (hello-app)
                                       :cors-max-age (constantly "600")
                                       :error-type 'cors:cors-option-error
                                       :error-function
                                       (lambda (request c)
                                         (declare (ignore request))
                                         (setf seen (restart-names c))
                                         (list 500 (list :content-type "text/plain")
                                               (list (princ-to-string c))))))
      (multiple-value-bind (status headers body)
          (send :options "/mapped/hello" `(("Origin" . ,+a+) ("Access-Control-Request-Method" . "GET")))
        (out "   OPTIONS /mapped/hello → ~d, body ~s, CORS headers ~s~%" status body headers)
        (out "   restarts seen by the error function (before unwinding): ~s~%" seen)
        (check status 500 "error-handler")))

    (out "~%e) The DECLINE restart: an error function that calls (decline c) lets the~%")
    (out "   error go on to the caller, as if the ERROR-HANDLER were not there.~%")
    (let ((handler (mw:make-handler '(mw:error-handler cors:cors-handler mwc:clack-handler)
                                    :app (hello-app)
                                    :cors-max-age (constantly "600")
                                    :error-type 'cors:cors-option-error
                                    :error-function (lambda (request c)
                                                      (declare (ignore request))
                                                      (out "   error function: invoking DECLINE~%")
                                                      (mw:decline c)))))
      (handler-case (progn (mw:handle handler (preflight-request))
                           (incf *checks*) (incf *mismatches*)
                           (out "   !! no error~%"))
        (cors:cors-option-error (c)
          (incf *checks*)
          (out "   the caller's HANDLER-CASE got the same error: ~a~%" c))))

    (out "~%f) (setf cors-handler-max-age) is a plain accessor: it does not check, but~%")
    (out "   the next request does.~%")
    (let ((h (cors-stack '(:cors-max-age 600) nil)))
      (setf (cors:cors-handler-max-age h) -5)
      (handler-case (progn (mw:handle h (preflight-request))
                           (incf *checks*) (incf *mismatches*)
                           (out "   !! no error~%"))
        (cors:cors-option-error (c)
          (incf *checks*)
          (out "   preflight after (setf … -5) → ~a~%" c))))))

;;; Section 9 ------------------------------------------------------------------------

(defun class-names (handler)
  (loop for c in (closer-mop:class-precedence-list (class-of handler))
        for name = (class-name c)
        until (eq name 'mw:handler)
        when (and name (symbol-package name)) collect (string-downcase (symbol-name name))))

(defun demo-composition ()
  (section "9. Composing CORS-HANDLER with the other mixins"
    (out "RESPONSE-HEADERS-HANDLER adds X-Content-Type-Options: nosniff. Its place in~%")
    (out "the mixin list decides whether a preflight answer gets it.~%")
    (let ((outside (mw:make-handler '(mwh:response-headers-handler cors:cors-handler mwc:clack-handler)
                                    :app (hello-app) :cors-origins (list +a+)
                                    :response-headers '(:x-content-type-options "nosniff")))
          (inside (mw:make-handler '(cors:cors-handler mwh:response-headers-handler mwc:clack-handler)
                                   :app (hello-app) :cors-origins (list +a+)
                                   :response-headers '(:x-content-type-options "nosniff"))))
      (mount "outside" outside)
      (mount "inside" inside)
      (loop for (name handler) in (list (list "outside" outside) (list "inside" inside))
            do (out "~%/~a/hello: ~{~a~^ > ~}~%" name (class-names handler))
               (loop for (method headers) in `((:options (("Origin" . ,+a+)
                                                          ("Access-Control-Request-Method" . "GET")))
                                               (:get (("Origin" . ,+a+))))
                     do (multiple-value-bind (status cors body app-ran-p r)
                            (send method (format nil "/~a/hello" name) headers)
                          (declare (ignore body))
                          (let ((nosniff (hp:response-header r "x-content-type-options")))
                            (out "  ~7a → ~d, app ~:[not run~;ran~], x-content-type-options ~a, allow-origin ~a~%"
                                 method status app-ran-p (or nosniff "(none)")
                                 (or (cdr (assoc "access-control-allow-origin" cors :test #'string=))
                                     "(none)"))
                            (when (and (eq method :options) (string= name "inside"))
                              (check nosniff nil "inside: the preflight does not reach it"))
                            (when (string= name "outside")
                              (check nosniff "nosniff" "outside: every answer gets it")))))))

    (out "~%TIMING-HANDLER outermost reports preflights too (they are answered inside it).~%")
    (let* ((reports '())
           (timed (mw:make-handler '(mwt:timing-handler cors:cors-handler mwc:clack-handler)
                                   :app (hello-app) :cors-origins (list +a+)
                                   :timing-report (lambda (request response seconds)
                                                    (push (list (getf (mwc:clack-request-env request)
                                                                      :request-method)
                                                                (first response)
                                                                (realp seconds))
                                                          reports)))))
      (mount "timed" timed)
      (send :options "/timed/hello" `(("Origin" . ,+a+) ("Access-Control-Request-Method" . "GET")))
      (send :get "/timed/hello" `(("Origin" . ,+a+)))
      (out "  reports (method, status, seconds is a real): ~s~%" (reverse reports))
      (check (length reports) 2 "two timing reports"))

    (out "~%A Clack streaming response: the CORS headers go into the streamed head~%")
    (out "through MAP-RESPONSE, before the first chunk.~%")
    (mount "stream" (cors-stack (list :cors-origins (list +a+) :cors-expose-headers '("X-Total"))
                                :stream))
    (multiple-value-bind (status cors body) (send :get "/stream/hello" `(("Origin" . ,+a+)))
      (out "  GET /stream/hello → ~d, body ~s~%" status body)
      (show-headers cors :indent 4)
      (check (cdr (assoc "access-control-allow-origin" cors :test #'string=)) +a+ "streamed head"))

    (out "~%Vary that already names Origin is not doubled (in process):~%")
    (let* ((h (mw:make-handler '(cors:cors-handler mwc:clack-handler)
                               :app (lambda (env) (declare (ignore env))
                                      (list 200 (list :vary "Accept, origin") (list "hi")))))
           (r (mw:handle h (make-instance 'mwc:clack-request :env (env :get "origin" +a+)))))
      (out "  app's Vary \"Accept, origin\" → headers ~s~%" (second r))
      (check (getf (second r) :vary) "Accept, origin" "Vary naming origin kept"))

    (out "~%INVALID-MIXINS and its USE-VALUE restart (0.1.1): listing CORS-HANDLER twice~%")
    (out "is refused; a HANDLER-BIND supplies the corrected list and MAKE-HANDLER goes on.~%")
    (let ((h (handler-bind ((mw:invalid-mixins
                              (lambda (c)
                                (out "  signalled: ~a~%" c)
                                (out "  invoking USE-VALUE with (cors-handler clack-handler)~%")
                                (invoke-restart 'use-value '(cors:cors-handler mwc:clack-handler)))))
               (mw:make-handler '(cors:cors-handler cors:cors-handler mwc:clack-handler)
                                :app (hello-app) :cors-origins (list +a+)))))
      (out "  built: ~{~a~^ > ~}; GET with Origin A → ~s~%" (class-names h)
           (second (mw:handle h (make-instance 'mwc:clack-request :env (env :get "origin" +a+))))))))

;;; Entry ------------------------------------------------------------------------------

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun run-demos (&key (port *port*))
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (let* ((*port* port)
         (*checks* 0) (*mismatches* 0) (*failed-sections* '())
         (*print-pretty* nil)
         (hp:*http-backend* (http-backend-async:make-async-backend))
         (hp:*http-client* (hp:make-http-client hp:*http-backend*)))
    (clrhash *mounts*)
    (out "middleware-cors ~a (cors-handler) on middleware-protocol ~a, middleware-backend-clack ~a,~%"
         (version-of "middleware-cors") (version-of "middleware-protocol") (version-of "middleware-backend-clack"))
    (out "policy-protocol ~a, logic-backend-datalog ~a,~%"
         (version-of "policy-protocol") (version-of "logic-backend-datalog"))
    (out "middleware-backend-blackbird ~a,~%" (version-of "middleware-backend-blackbird"))
    (out "middleware-timing ~a, middleware-headers ~a, http-server-backend-hunchentoot ~a,~%"
         (version-of "middleware-timing") (version-of "middleware-headers") (version-of "http-server-backend-hunchentoot"))
    (out "http-backend-async ~a on event-backend-libuv ~a (~a ~a)~%"
         (version-of "http-backend-async") (version-of "event-backend-libuv")
         (lisp-implementation-type) (lisp-implementation-version))
    (srv:with-server (server #'dispatch :port port)
      (out "serving on http://~a:~d/ (Hunchentoot)~%" (srv:server-host server) (srv:server-port server))
      (demo-configs)
      (demo-cases)
      (demo-explain)
      (demo-refused)
      (demo-layer)
      (demo-one-policy)
      (demo-functions)
      (demo-option-errors)
      (demo-composition)
      (demo-deferred-errors)
      (demo-threads)
      (demo-origin-guard))
    (out "~&~%server stopped~%")
    (banner "Summary")
    (out "~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (values *mismatches*)))
