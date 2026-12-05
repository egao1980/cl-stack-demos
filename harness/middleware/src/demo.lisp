;;;; harness-demos-middleware: middleware-cors 0.1.0's CORS mixin,
;;;; CORS-HANDLER (middleware-protocol#4), on a real loopback server, checked
;;;; against the CORS protocol of the WHATWG Fetch Standard.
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

(defparameter +configs+
  `(("default" () nil :varies)
    ("listed" (:cors-origins (,+a+ ,+b+)) nil :varies)
    ("one" (:cors-origins ,+a+) nil :varies)
    ("expose" (:cors-origins (,+a+ ,+b+) :cors-expose-headers ("X-Total")) :total :varies)
    ("preflight" (:cors-origins (,+a+ ,+b+) :cors-methods ("GET" "POST" "PUT")
                  :cors-allow-headers ("Content-Type" "X-Token") :cors-max-age 600)
     nil :varies)
    ("creds" (:cors-origins (,+a+ ,+b+) :cors-credentials t) nil :varies)
    ("creds-all" (:cors-credentials t) nil :varies)
    ("wildcard" (:cors-send-wildcard t) nil :star)
    ("wildcard-creds" (:cors-send-wildcard t :cors-credentials t) nil :varies)
    ("star" (:cors-methods ("*") :cors-allow-headers ("*") :cors-expose-headers ("*")
             :cors-send-wildcard t)
     :total :star)
    ("star-creds" (:cors-methods ("*") :cors-allow-headers ("*") :cors-expose-headers ("*")
                   :cors-credentials t)
     :total :varies)
    ("slash" (:cors-origins ("https://a.example/")) nil :varies)
    ("vary" (:cors-origins (,+a+ ,+b+)) :vary :varies)
    ("own-acao" (:cors-origins (,+a+ ,+b+)) :own-acao nil)
    ("pattern" (:cors-origins ,#'trusted-origins) nil :varies)))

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
                                        (if (functionp v)
                                            "#'trusted-origins"
                                            (let ((*print-pretty* nil)) (prin1-to-string v)))))
                  (case variant
                    (:vary "sets its own Vary: Accept-Encoding")
                    (:total "sets X-Total: 42 and X-Secret: s3")
                    (:own-acao "sets its own Access-Control-Allow-Origin: https://app.example"))))
    (let ((handler (cors-stack '() nil)))
      (out "~%A default handler's options (the accessors):~%")
      (out "  origins ~s, methods ~s,~%  allow-headers ~s, expose-headers ~s, credentials ~s,~%  max-age ~s, send-wildcard ~s~%"
           (cors:cors-handler-origins handler) (cors:cors-handler-methods handler)
           (cors:cors-handler-allow-headers handler) (cors:cors-handler-expose-headers handler)
           (cors:cors-handler-credentials handler) (cors:cors-handler-max-age handler)
           (cors:cors-handler-send-wildcard handler))
      (out "  its class: anonymous, from MAKE-HANDLER; mixins ~{~a~^ > ~} > handler~%"
           (class-names handler)))))

;;; Section 2 ------------------------------------------------------------------------

(defparameter +issues+
  '((:vary . "https://github.com/egao1980/middleware-cors/issues/3")
    (:method-case . "https://github.com/egao1980/middleware-cors/issues/4")
    (:star . "https://github.com/egao1980/middleware-cors/issues/5")
    (:bad-origin . "https://github.com/egao1980/middleware-cors/issues/6"))
  "Departures from the spec, filed on middleware-cors.")

(defparameter +cases+
  `(;; Simple requests: no preflight (4.1 step 12).
    (:id "get-default" :config "default" :origin ,+a+ :method "GET"
     :intent :allow :why "origins :all")
    (:id "get-listed" :config "listed" :origin ,+b+ :method "GET"
     :intent :allow :why "B is listed")
    (:id "get-refused" :config "listed" :origin ,+evil+ :method "GET"
     :intent :refuse :why "evil is not listed" :issue :vary)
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
     :intent :refuse :why "http is another origin" :issue :vary)
    (:id "get-other-port" :config "one" :origin "https://a.example:8443" :method "GET"
     :intent :refuse :why "port 8443 is another origin" :issue :vary)
    (:id "get-slash-config" :config "slash" :origin ,+a+ :method "GET"
     :intent :refuse :why "the configured \"https://a.example/\" is no serialized origin"
     :issue :vary)
    (:id "get-null" :config "listed" :origin "null" :method "GET"
     :intent :refuse :why "null is not listed" :issue :vary)
    (:id "get-null-creds-all" :config "creds-all" :origin "null" :method "GET"
     :credentials :include
     :intent :allow :why "origins :all takes null too (sandboxed frames, data: URLs)")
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
     :intent :allow :why "the library matches methods with STRING-EQUAL"
     :issue :method-case)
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
     :issue :star)
    (:id "preflight-star-creds" :config "star-creds" :origin ,+a+ :method "PUT"
     :headers (("X-Token" . "t1")) :credentials :include
     :intent :refuse :why "with credentials \"*\" is a plain name (3.3.5)")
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
     :method "GET" :intent :refuse :why "not under .trusted.example" :issue :vary)
    ;; Requests no browser's fetch() makes: the server-side rules only.
    (:id "options-no-acrm" :config "preflight" :raw t :method :options
     :headers (("Origin" . ,+a+)) :app-runs t
     :why "no Access-Control-Request-Method: not a preflight (3.3.2), the app answers")
    (:id "get-no-origin" :config "listed" :raw t :method :get :headers () :app-runs t
     :why "not a CORS request: no CORS headers" :issue :vary)
    (:id "get-no-origin-wildcard" :config "wildcard" :raw t :method :get :headers () :app-runs t
     :why "a static * is to be sent on every response" :issue :vary)
    (:id "two-origin-headers" :config "default" :raw t :method :get
     :headers (("Origin" . ,+a+) ("Origin" . ,+b+)) :app-runs t
     :why "RFC 6454 7.3: a browser never sends two Origin headers" :issue :bad-origin)
    (:id "origin-list" :config "default" :raw t :method :get
     :headers (("Origin" . ,(format nil "~a ~a" +a+ +b+))) :app-runs t
     :why "RFC 6454 7.1 origin-list; Fetch never sends one" :issue :bad-origin))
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
  (destructuring-bind (&key config method headers app-runs &allow-other-keys) case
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
        (nreverse findings)))))

(defun demo-cases ()
  (section "2. Real requests, checked against the Fetch Standard"
    (out "Each case is a fetch() call from a page at the given origin (or a raw request).~%")
    (out "The demo builds what a browser sends: a CORS-preflight first when 4.1 step 12~%")
    (out "asks for one (4.8 steps 1-5), then the request. src/oracle.lisp applies the~%")
    (out "spec's CORS-preflight fetch (4.8 step 7) and CORS check (4.10) to the real~%")
    (out "response headers. \"intent\" is what the configuration means to allow. A case~%")
    (out "where the verdict and the intent differ, or a server-side rule fails, is a~%")
    (out "finding. Spec: ~a (read 2026-12-05).~%" +fetch-url+)
    (let ((matched 0) (known 0) (unexpected 0) (known-ids '()))
      (loop for case in +cases+
            for n from 1
            do (destructuring-bind (&key id config raw intent why issue &allow-other-keys) case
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
                   (let ((url (cdr (assoc issue +issues+))))
                     (cond ((and findings url)
                            (incf known) (push id known-ids)
                            (out "~&    => FINDING, filed: ~a~%~{~&       - ~a~%~}" url findings))
                           (findings
                            (incf unexpected) (incf *mismatches*)
                            (out "~&    !! UNEXPECTED FINDING~%~{~&       - ~a~%~}" findings))
                           (url
                            (incf unexpected) (incf *mismatches*)
                            (out "~&    !! listed under ~a, but no finding~%" url))
                           (t (incf matched)
                              (out "~&    => as meant~%")))))))
      (out "~&~%~d cases: ~d as meant, ~d findings (filed), ~d unexpected.~%"
           (length +cases+) matched known unexpected)
      (loop for (key . url) in +issues+
            for ids = (loop for case in +cases+
                            when (and (eq (getf case :issue) key)
                                      (member (getf case :id) known-ids :test #'string=))
                              collect (getf case :id))
            do (out "  ~a: ~{~a~^, ~}~%" url ids)))))

;;; Section 3 ------------------------------------------------------------------------

(defun demo-functions ()
  (section "3. Option values that are functions of the request"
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

;;; Section 4 ------------------------------------------------------------------------

(defun restart-names (condition)
  (remove-duplicates (mapcar #'restart-name (compute-restarts condition)) :from-end t))

(defun demo-type-errors ()
  (section "4. Bad option values signal TYPE-ERROR"
    (out "A plain value of the wrong type is refused at MAKE-INSTANCE:~%")
    (loop for initargs in '((:cors-max-age -1) (:cors-max-age "600") (:cors-origins 42)
                            (:cors-origins ("https://a.example" :b)) (:cors-methods "GET")
                            (:cors-allow-headers :some) (:cors-expose-headers ("X-Total" 7)))
          do (handler-case
                 (progn (cors-stack initargs nil)
                        (incf *mismatches*)
                        (out "  !! ~s was accepted~%" initargs))
               (type-error (c)
                 (incf *checks*)
                 (let ((*print-pretty* nil))
                   (out "  ~30s → TYPE-ERROR, datum ~s,~%  ~30a   expected ~s~%" initargs
                        (type-error-datum c) "" (type-error-expected-type c))))))
    (out "~%The library offers no restart for these: (compute-restarts) at the signal~%")
    (out "has only the caller's. Here: ~s~%"
         (block nil
           (handler-bind ((type-error (lambda (c) (return (restart-names c)))))
             (with-simple-restart (demo-skip "demo's own restart")
               (cors-stack '(:cors-max-age -1) nil)))))
    (out "~%(:cors-origins nil) is an empty list of origins, valid: every origin refused.~%")
    (out "  GET with Origin A → ~s~%"
         (let ((h (cors-stack '(:cors-origins ()) nil)))
           (second (mw:handle h (make-instance 'mwc:clack-request
                                               :env (env :get "origin" +a+))))))

    (out "~%A function's value is checked when a request with Origin is handled.~%")
    (out "The handler: (:cors-max-age (lambda (request) \"600\")), a string.~%")
    (let ((bad (cors-stack (list :cors-max-age (constantly "600")) nil)))
      (mount "bad" bad)
      (out "~%a) In process: (handle handler preflight-request)~%")
      (handler-case (mw:handle bad (make-instance 'mwc:clack-request
                                                  :env (env :options "origin" +a+
                                                            "access-control-request-method" "GET")))
        (type-error (c)
          (incf *checks*)
          (out "   → TYPE-ERROR, datum ~s, expected ~s~%" (type-error-datum c)
               (type-error-expected-type c))))
      (out "   A simple GET does not read max-age, so it is not refused: ~s~%"
           (second (mw:handle bad (make-instance 'mwc:clack-request
                                                 :env (env :get "origin" +a+)))))
      (out "~%b) Over HTTP with nothing to catch it: the error leaves the middleware and~%")
      (out "   Clack's Hunchentoot handler answers 500. It prints the error on stderr,~%")
      (out "   the next lines (no newline at its end):~%")
      (finish-output)
      (multiple-value-bind (status headers body)
          (send :options "/bad/hello" `(("Origin" . ,+a+) ("Access-Control-Request-Method" . "GET")))
        (finish-output *error-output*)
        (out "~%   OPTIONS /bad/hello (preflight) → ~d ~s, CORS headers ~s~%" status body headers)
        (check status 500 "bad option over HTTP")))

    (out "~%c) ERROR-HANDLER (middleware-protocol) outside CORS-HANDLER maps the TYPE-ERROR to a response.~%")
    (out "   (make-handler '(error-handler cors-handler clack-handler)~%")
    (out "                 :error-type 'type-error :error-function (lambda (request c) …))~%")
    (let ((seen '()))
      (mount "mapped" (mw:make-handler '(mw:error-handler cors:cors-handler mwc:clack-handler)
                                       :app (hello-app)
                                       :cors-max-age (constantly "600")
                                       :error-type 'type-error
                                       :error-function
                                       (lambda (request c)
                                         (declare (ignore request))
                                         (setf seen (restart-names c))
                                         (list 500 (list :content-type "text/plain")
                                               (list (format nil "bad CORS option: ~s is not ~s"
                                                             (type-error-datum c)
                                                             (type-error-expected-type c)))))))
      (multiple-value-bind (status headers body)
          (send :options "/mapped/hello" `(("Origin" . ,+a+) ("Access-Control-Request-Method" . "GET")))
        (out "   OPTIONS /mapped/hello → ~d, body ~s, CORS headers ~s~%" status body headers)
        (out "   restarts seen by the error function (before unwinding): ~s~%" seen)))

    (out "~%d) The DECLINE restart: an error function that calls (decline c) lets the~%")
    (out "   TYPE-ERROR go on to the caller, as if the ERROR-HANDLER were not there.~%")
    (let ((handler (mw:make-handler '(mw:error-handler cors:cors-handler mwc:clack-handler)
                                    :app (hello-app)
                                    :cors-max-age (constantly "600")
                                    :error-type 'type-error
                                    :error-function (lambda (request c)
                                                      (declare (ignore request))
                                                      (out "   error function: invoking DECLINE~%")
                                                      (mw:decline c)))))
      (handler-case
          (mw:handle handler (make-instance 'mwc:clack-request
                                            :env (env :options "origin" +a+
                                                      "access-control-request-method" "GET")))
        (type-error (c)
          (incf *checks*)
          (out "   the caller's HANDLER-CASE got the same TYPE-ERROR: datum ~s~%"
               (type-error-datum c)))))

    (out "~%e) (setf cors-handler-max-age) is a plain accessor: it does not check, but~%")
    (out "   the value is checked when it is used.~%")
    (let ((h (cors-stack '(:cors-max-age 600) nil)))
      (setf (cors:cors-handler-max-age h) -5)
      (handler-case (progn (mw:handle h (make-instance 'mwc:clack-request
                                                      :env (env :options "origin" +a+
                                                                "access-control-request-method" "GET")))
                           (out "   !! no error~%"))
        (type-error (c)
          (incf *checks*)
          (out "   preflight after (setf … -5) → TYPE-ERROR, datum ~s, expected ~s~%"
               (type-error-datum c) (type-error-expected-type c)))))))

;;; Section 5 ------------------------------------------------------------------------

(defun class-names (handler)
  (loop for c in (closer-mop:class-precedence-list (class-of handler))
        for name = (class-name c)
        until (eq name 'mw:handler)
        when (and name (symbol-package name)) collect (string-downcase (symbol-name name))))

(defun demo-composition ()
  (section "5. Composing CORS-HANDLER with the other mixins"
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
    (out "middleware-timing ~a, middleware-headers ~a, http-server-backend-hunchentoot ~a,~%"
         (version-of "middleware-timing") (version-of "middleware-headers") (version-of "http-server-backend-hunchentoot"))
    (out "http-backend-async ~a on event-backend-libuv ~a (~a ~a)~%"
         (version-of "http-backend-async") (version-of "event-backend-libuv")
         (lisp-implementation-type) (lisp-implementation-version))
    (srv:with-server (server #'dispatch :port port)
      (out "serving on http://~a:~d/ (Hunchentoot)~%" (srv:server-host server) (srv:server-port server))
      (demo-configs)
      (demo-cases)
      (demo-functions)
      (demo-type-errors)
      (demo-composition))
    (out "~&~%server stopped~%")
    (banner "Summary")
    (out "~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (values *mismatches*)))
