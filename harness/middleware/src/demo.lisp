;;;; harness-demos-middleware: middleware-protocol 0.2.0's CORS mixin,
;;;; CORS-HANDLER (middleware-protocol#4), on a real loopback server.
;;;;
;;;; Each CORS configuration is a handler composed with MAKE-HANDLER,
;;;; (cors-handler clack-handler), turned into a Clack app with CLACK-APP and
;;;; mounted under /<config>/ of one Hunchentoot server (http-server-protocol).
;;;; The requests go over 127.0.0.1 through http-backend-async on libuv. The
;;;; same cases run through Flask-CORS (python/flask_cors_cases.py, with uv and
;;;; Flask's test client) and the two sets of headers are compared.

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
own Access-Control-Allow-Origin, :STREAM answers with a Clack streaming response."
  (lambda (env)
    (declare (ignore env))
    (incf *app-calls*)
    (ecase variant
      ((nil) (list 200 (list :content-type "text/plain") (list "hi")))
      (:vary (list 200 (list :content-type "text/plain" :vary "Accept-Encoding") (list "hi")))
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
  "https://<lowercase letters>.trusted.example: the regex of the Flask side."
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

;;; The CORS configurations: name, initargs, app variant, Flask-CORS options (the
;;; Python file has the same table).

(defparameter +configs+
  `(("default" () nil "{}")
    ("listed" (:cors-origins (,+a+ ,+b+)) nil "origins=[A, B]")
    ("one" (:cors-origins ,+a+) nil "origins=A")
    ("expose" (:cors-origins (,+a+ ,+b+) :cors-expose-headers ("X-Total" "X-Page")) nil
     "origins=[A, B], expose_headers=[X-Total, X-Page]")
    ("preflight" (:cors-origins (,+a+ ,+b+) :cors-methods ("GET" "POST" "PUT")
                  :cors-allow-headers ("Content-Type" "X-Token") :cors-max-age 600)
     nil "origins=[A, B], methods=[GET, POST, PUT], allow_headers=[Content-Type, X-Token], max_age=600")
    ("creds" (:cors-origins (,+a+ ,+b+) :cors-credentials t) nil
     "origins=[A, B], supports_credentials=True")
    ("creds-all" (:cors-credentials t) nil "supports_credentials=True")
    ("wildcard" (:cors-send-wildcard t) nil "send_wildcard=True")
    ("wildcard-creds" (:cors-send-wildcard t :cors-credentials t) nil
     "send_wildcard=True, supports_credentials=True")
    ("vary" (:cors-origins (,+a+ ,+b+)) :vary "origins=[A, B]")
    ("own-acao" (:cors-origins (,+a+ ,+b+)) :own-acao "origins=[A, B]")
    ("pattern" (:cors-origins ,#'trusted-origins) nil
     "origins=[re.compile(r\"https://[a-z]+\\.trusted\\.example\")]")))

(defun cors-stack (initargs variant)
  "The handler of one configuration: (cors-handler clack-handler)."
  (apply #'mw:make-handler '(mwc:cors-handler mwc:clack-handler)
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

(defun send (method path headers)
  "Send METHOD to PATH on the loopback server with the HEADERS alist. Returns
(values status cors-headers body app-ran-p response)."
  (let* ((before *app-calls*)
         (r (http:request method (format nil "http://127.0.0.1:~d~a" *port* path)
                          :headers headers :timeout 10 :max-redirects 0))
         (body (hp:response-body r)))
    (values (hp:response-status r)
            (cors-headers-of r)
            (if (stringp body) body (map 'string #'code-char body))
            (/= before *app-calls*)
            r)))

(defun cors-header-name-p (name)
  (let ((name (string-downcase name)))
    (or (string= name "vary")
        (and (> (length name) 15) (string= "access-control-" name :end2 15)))))

(defun cors-headers-of (response)
  "The Access-Control-* and Vary headers of RESPONSE: a sorted alist."
  (let ((pairs '()))
    (maphash (lambda (name value)
               (when (cors-header-name-p name)
                 (push (cons (string-downcase name) value) pairs)))
             (hp:response-headers response))
    (sort pairs #'string< :key #'car)))

(defun show-headers (headers &key (indent 14))
  (if headers
      (loop for (name . value) in headers
            do (out "~&~va~a: ~a~%" indent "" name value))
      (out "~&~va(no CORS headers)~%" indent "")))

(defun show-request (headers)
  (out "~&    request   ~:[(no headers)~;~:*~{~a~^ | ~}~]~%"
       (loop for (name . value) in headers collect (format nil "~a: ~a" name value))))

;;; Comparing with Flask-CORS ---------------------------------------------------------

(defparameter +list-headers+
  '("vary" "access-control-allow-methods" "access-control-allow-headers"
    "access-control-expose-headers")
  "Headers whose value is a list: compared as sets of lowercased items.")

(defun split-list (value)
  (loop for start = 0 then (1+ end)
        for end = (position #\, value :start start)
        for item = (string-trim " " (subseq value start end))
        unless (string= item "") collect (string-downcase item)
        while end))

(defun fold-headers (alist)
  "ALIST with repeated names joined by \", \" (RFC 9110 5.3, as a client sees them)."
  (let ((folded '()))
    (loop for (name . value) in alist
          for cell = (assoc name folded :test #'string=)
          do (if cell
                 (setf (cdr cell) (format nil "~a, ~a" (cdr cell) value))
                 (push (cons name value) folded)))
    (sort folded #'string< :key #'car)))

(defun comparable (alist)
  (loop for (name . value) in (fold-headers alist)
        collect (cons name (if (member name +list-headers+ :test #'string=)
                               (sort (split-list value) #'string<)
                               value))))

(defvar *flask* (make-hash-table :test 'equal) "Case id → the Flask-CORS result plist.")
(defvar *flask-versions* nil)

(defun python-script ()
  (merge-pathnames "python/flask_cors_cases.py"
                   (asdf:system-source-directory "harness-demos-middleware")))

(defun run-flask-cases ()
  "Run the Python side once; fill *FLASK*. Returns T when it ran."
  (handler-case
      (multiple-value-bind (code output error-output)
          (proc:run (list "uv" "run" "-q" "--with" "flask" "--with" "flask-cors>=6"
                          "python" "-I" (namestring (python-script)))
                    :output :string :error-output :string :timeout 600)
        (cond ((eql code 0)
               (with-input-from-string (in output)
                 (let ((*read-eval* nil) (*package* (find-package :keyword)))
                   (loop for form = (read in nil in)
                         until (eq form in)
                         do (if (getf form :id)
                                (setf (gethash (getf form :id) *flask*) form)
                                (setf *flask-versions* form)))))
               t)
              (t (out "~&uv run failed (exit ~a):~%~a~%" code error-output) nil)))
    (error (c) (out "~&could not run uv: ~a~%" c) nil)))

;;; Section 1 ------------------------------------------------------------------------

(defun demo-configs ()
  (section "1. The CORS stacks on a loopback Hunchentoot server"
    (out "Each configuration is one handler, mounted under /<name>/hello:~%")
    (out "  (make-handler '(cors-handler clack-handler) :app #'hello-app <initargs>)~%")
    (out "The leftmost mixin is the outermost layer, so CORS-HANDLER's HANDLE :AROUND~%")
    (out "runs before the Clack app. A = ~a, B = ~a.~%~%" +a+ +b+)
    (loop for (name initargs variant flask) in +configs+
          do (mount name (cors-stack initargs variant))
             (out "/~a/hello~%    CL     ~:[(defaults)~;~:*~{~a~^ ~}~]~%    Flask  CORS(app, ~a)~%~@[    app    ~a~%~]"
                  name
                  (loop for (k v) on initargs by #'cddr
                        collect (format nil "~s ~a" k
                                        (if (functionp v)
                                            "#'trusted-origins"
                                            (let ((*print-pretty* nil)) (prin1-to-string v)))))
                  flask
                  (case variant
                    (:vary "sets its own Vary: Accept-Encoding")
                    (:own-acao "sets its own Access-Control-Allow-Origin: https://app.example"))))
    (let ((handler (cors-stack '() nil)))
      (out "~%A default handler's options (the accessors):~%")
      (out "  origins ~s, methods ~s,~%  allow-headers ~s, expose-headers ~s, credentials ~s,~%  max-age ~s, send-wildcard ~s~%"
           (mwc:cors-handler-origins handler) (mwc:cors-handler-methods handler)
           (mwc:cors-handler-allow-headers handler) (mwc:cors-handler-expose-headers handler)
           (mwc:cors-handler-credentials handler) (mwc:cors-handler-max-age handler)
           (mwc:cors-handler-send-wildcard handler))
      (out "  its class: anonymous, from MAKE-HANDLER; mixins ~{~a~^ > ~} > handler~%"
           (class-names handler)))))

;;; Section 2 ------------------------------------------------------------------------

(defparameter +cases+
  `(("get-default" "default" :get (("Origin" . ,+a+)))
    ("get-listed" "listed" :get (("Origin" . ,+b+)))
    ("get-refused" "listed" :get (("Origin" . ,+evil+)))
    ("get-no-origin" "listed" :get ())
    ("post-listed" "listed" :post (("Origin" . ,+a+)))
    ("get-one-origin" "one" :get (("Origin" . ,+a+)))
    ("get-expose" "expose" :get (("Origin" . ,+a+)))
    ("preflight-ok" "preflight" :options
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "PUT")
      ("Access-Control-Request-Headers" . "content-type, x-token")))
    ("preflight-bad-method" "preflight" :options
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "DELETE")))
    ("preflight-bad-header" "preflight" :options
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "POST")
      ("Access-Control-Request-Headers" . "x-token, x-other")))
    ("preflight-refused" "preflight" :options
     (("Origin" . ,+evil+) ("Access-Control-Request-Method" . "GET")))
    ("options-plain" "preflight" :options (("Origin" . ,+a+)))
    ("preflight-default" "default" :options
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "DELETE")
      ("Access-Control-Request-Headers" . "X-Custom")))
    ("get-creds" "creds" :get (("Origin" . ,+a+)))
    ("get-creds-all" "creds-all" :get (("Origin" . ,+a+)))
    ("preflight-creds-all" "creds-all" :options
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "POST")))
    ("get-wildcard" "wildcard" :get (("Origin" . ,+a+)))
    ("preflight-wildcard" "wildcard" :options
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "GET")))
    ("get-wildcard-creds" "wildcard-creds" :get (("Origin" . ,+a+)))
    ("get-vary" "vary" :get (("Origin" . ,+a+)))
    ("get-own-acao" "own-acao" :get (("Origin" . ,+a+)))
    ("get-pattern" "pattern" :get (("Origin" . "https://api.trusted.example")))
    ("get-pattern-refused" "pattern" :get (("Origin" . "https://trusted.example.evil"))))
  "id, config, method, request headers. The same table is in python/flask_cors_cases.py.")

(defparameter +known-differences+
  '(("get-no-origin"
     "Flask-CORS's always_send adds the first configured origin to a request"
     "without Origin; cors-handler leaves a request without Origin alone.")
    ("get-one-origin"
     "Flask-CORS omits Vary: Origin for a single configured origin. cors-handler"
     "sends it with every echoed origin: a refused origin gets no CORS headers,"
     "so the answer does depend on Origin and a cache must key on it.")
    ("get-wildcard-creds"
     "Flask-CORS refuses send_wildcard with supports_credentials when CORS() is"
     "set up (ValueError). cors-handler accepts the pair and echoes the origin"
     "with credentials, never \"*\" (the brief's rule)."))
  "Cases that differ on purpose (the capability brief's parity notes, and one more).")

(defparameter +expected-cl+
  `(("get-listed" . (("access-control-allow-origin" . ,+b+) ("vary" . "Origin")))
    ("get-refused" . ())
    ("get-no-origin" . ())
    ("preflight-bad-method" . (("access-control-allow-origin" . ,+a+) ("vary" . "Origin")))
    ("preflight-refused" . ())
    ("get-wildcard" . (("access-control-allow-origin" . "*")))
    ("get-wildcard-creds" . (("access-control-allow-credentials" . "true")
                             ("access-control-allow-origin" . ,+a+) ("vary" . "Origin")))
    ("get-vary" . (("access-control-allow-origin" . ,+a+) ("vary" . "Accept-Encoding, Origin")))
    ("get-own-acao" . (("access-control-allow-origin" . "https://app.example"))))
  "Self-checks on the CL side alone, independent of Flask.")

(defun demo-cases ()
  (section "2. Real requests, next to Flask-CORS"
    (let ((flask-p (run-flask-cases))
          (agree 0) (known 0) (unexpected 0))
      (if flask-p
          (out "Flask-CORS ~a on Flask ~a (python/flask_cors_cases.py, Flask's test client).~%"
               (getf *flask-versions* :flask-cors) (getf *flask-versions* :flask))
          (out "!! the Flask side did not run; only the CL side is shown.~%"))
      (out "Only Access-Control-* and Vary are shown. List-valued headers are compared~%")
      (out "as sets (Flask-CORS sorts them), and a header sent twice counts as one~%")
      (out "comma-joined header, as an HTTP client sees it.~%")
      (loop for (id config method headers) in +cases+
            for n from 1
            do (multiple-value-bind (status cl-headers body app-ran-p)
                   (send method (format nil "/~a/hello" config) headers)
                 (declare (ignore body))
                 (out "~&~%~2d. ~a: ~a /~a/hello~%" n id method config)
                 (show-request headers)
                 (out "~&    CL        ~d, the app ~:[did not run~;ran~]~%" status app-ran-p)
                 (show-headers cl-headers)
                 (let ((expected (assoc id +expected-cl+ :test #'string=)))
                   (when expected (check cl-headers (cdr expected) id)))
                 (when (search "preflight" id)
                   (check app-ran-p nil (format nil "~a: a preflight never reaches the app" id)))
                 (when flask-p
                   (let* ((flask (gethash id *flask*))
                          (note (cdr (assoc id +known-differences+ :test #'string=))))
                     (cond ((getf flask :error)
                            (out "~&    Flask     ~a~%" (getf flask :error)))
                           ((and (eql (getf flask :status) status)
                                 (equal (comparable (getf flask :headers)) (comparable cl-headers)))
                            (out "~&    Flask     ~d, the same headers~%" (getf flask :status)))
                           (t
                            (out "~&    Flask     ~d~%" (getf flask :status))
                            (show-headers (getf flask :headers))))
                     (let ((same (and (not (getf flask :error))
                                      (eql (getf flask :status) status)
                                      (equal (comparable (getf flask :headers))
                                             (comparable cl-headers)))))
                       (cond ((and same (not note)) (incf agree) (out "~&    => agree~%"))
                             ((and (not same) note)
                              (incf known)
                              (out "~&    => differs on purpose:~%~{~&       ~a~%~}" note))
                             (same (incf unexpected) (incf *mismatches*)
                                   (out "~&    !! agree, but listed as a known difference~%"))
                             (t (incf unexpected) (incf *mismatches*)
                                (out "~&    !! UNEXPECTED DIFFERENCE~%")))))))
               (incf *checks*))
      (when flask-p
        (out "~&~%~d cases: ~d agree, ~d differ on purpose, ~d differ unexpectedly.~%"
             (length +cases+) agree known unexpected)))))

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

    (out "~%c) ERROR-HANDLER (0.1.x) outside CORS-HANDLER maps the TYPE-ERROR to a response.~%")
    (out "   (make-handler '(error-handler cors-handler clack-handler)~%")
    (out "                 :error-type 'type-error :error-function (lambda (request c) …))~%")
    (let ((seen '()))
      (mount "mapped" (mw:make-handler '(mw:error-handler mwc:cors-handler mwc:clack-handler)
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
    (let ((handler (mw:make-handler '(mw:error-handler mwc:cors-handler mwc:clack-handler)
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
      (setf (mwc:cors-handler-max-age h) -5)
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
  (section "5. Composing CORS-HANDLER with the 0.1.x mixins"
    (out "RESPONSE-HEADERS-HANDLER adds X-Content-Type-Options: nosniff. Its place in~%")
    (out "the mixin list decides whether a preflight answer gets it.~%")
    (let ((outside (mw:make-handler '(mwc:response-headers-handler mwc:cors-handler mwc:clack-handler)
                                    :app (hello-app) :cors-origins (list +a+)
                                    :response-headers '(:x-content-type-options "nosniff")))
          (inside (mw:make-handler '(mwc:cors-handler mwc:response-headers-handler mwc:clack-handler)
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
           (timed (mw:make-handler '(mw:timing-handler mwc:cors-handler mwc:clack-handler)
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
    (let* ((h (mw:make-handler '(mwc:cors-handler mwc:clack-handler)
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
                                (invoke-restart 'use-value '(mwc:cors-handler mwc:clack-handler)))))
               (mw:make-handler '(mwc:cors-handler mwc:cors-handler mwc:clack-handler)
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
    (clrhash *flask*)
    (out "middleware-protocol ~a (cors-handler), http-server-backend-hunchentoot ~a,~%"
         (version-of "middleware-protocol") (version-of "http-server-backend-hunchentoot"))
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
