;;;; harness-demos-http-server-media-type: the http-server-protocol 0.10.0
;;;; request media type check (http-server-protocol#64) in process and over
;;;; real loopback HTTP, plus the transports that now use it.

(in-package #:harness-demos-http-server-media-type)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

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

(defun octets (string)
  (encoding-protocol:encode string :encoding :utf-8))

(defun env (content-type body)
  "A Clack env: :CONTENT-TYPE, :CONTENT-LENGTH and the body octets as :RAW-BODY."
  (let ((bytes (octets body)))
    (list* :request-method :post :path-info "/"
           :content-length (length bytes)
           :raw-body bytes
           (and content-type (list :content-type content-type)))))

;;; 1. The predicate ----------------------------------------------------------

(defparameter *table*
  '(("application/json" "application/json" t)
    ("Application/JSON; charset=utf-8" "application/json" t)
    ("application/json" "application/*" t)
    ("text/plain" "*/*" t)
    ("text/plain; charset=utf-8" "text/plain; charset=utf-8" t)
    ("text/plain" "text/plain; charset=utf-8" nil)
    ("application/vnd.api+json" "application/json" nil)
    ("text/plain" "application/json" nil)
    ("" "application/json" nil)
    ("not a media type" "application/json" nil)
    (nil "application/json" nil))
  "Content-Type, pattern, expected REQUEST-MEDIA-TYPE-P.")

(defun section-predicate ()
  (section "1. request-media-type-p: Content-Type against a pattern (body not read)"
    (out "  ~36a ~28a ~a~%" "Content-Type" "pattern" "match")
    (loop for (ct pattern expected) in *table*
          for got = (srv:request-media-type-p (env ct "{}") pattern)
          do (out "  ~36s ~28s ~a~%" ct pattern (if got "yes" "no"))
             (check got expected (format nil "~s vs ~s" ct pattern)))))

;;; 2. :require-type and its condition ----------------------------------------

(defun section-condition ()
  (section "2. request-body-text :require-type: 415 condition before the body is read"
    (out "application/json body: ~s~%"
         (check (srv:request-body-text (env "application/json" "{\"n\":1}")
                                       :require-type "application/json")
                "{\"n\":1}" "json body"))
    (let ((e (env "text/plain" "hello")))
      (handler-case (srv:request-body-text e :require-type "application/json")
        (srv:request-body-unsupported-media-type (c)
          (out "text/plain body: signals ~s~%" (type-of c))
          (out "  report:        ~a~%" c)
          (out "  status:        ~a~%" (check (srv:request-body-error-status c) 415 "status"))
          (out "  expected:      ~s~%" (srv:request-body-expected-media-type c))
          (out "  content-type:  ~s~%" (srv:request-body-content-type c))
          (out "  a request-body-error too: ~a~%"
               (check (typep c 'srv:request-body-error) t "subtype"))
          (let ((r (srv:request-body-error-response c)))
            (out "  request-body-error-response: ~s~%" r)
            (check (first r) 415 "response status")))))
    (out "no Content-Type at all: ")
    (handler-case (progn (srv:request-body-text (env nil "{}") :require-type "application/json")
                         (out "read (unexpected)~%"))
      (srv:request-body-unsupported-media-type (c)
        (out "~a~%" c)
        (check (srv:request-body-content-type c) nil "missing content-type")))
    (out "restart CONTINUE (handler-bind) reads the text/plain body anyway: ")
    (let ((text (handler-bind ((srv:request-body-unsupported-media-type
                                 (lambda (c)
                                   (out "[handler saw ~s] " (srv:request-body-content-type c))
                                   (invoke-restart 'continue))))
                  (srv:request-body-text (env "text/plain" "hello")
                                         :require-type "application/json"))))
      (out "~s~%" text)
      (check text "hello" "continue restart"))))

;;; 3. Over the wire ----------------------------------------------------------

(defmacro with-client (() &body body)
  `(let ((http-backend-async:*event-backend-maker*
           (lambda () (event-backend-libuv:make-libuv-backend)))
         (hp:*http-backend* (http-backend-async:make-async-backend)))
     ,@body))

(defun body-string (response)
  (let ((b (hp:response-body response)))
    (if (or (stringp b) (vectorp b) (streamp b))
        (encoding-protocol:decode b :encoding :utf-8)
        "")))

(defun post (url body &rest headers)
  "POST BODY to URL with HEADERS (an alist); → status, body text."
  (let ((res (http:post url :content body :headers headers)))
    (values (hp:response-status res) (body-string res))))

(defvar *seen* '() "Content-Type values the notes app saw, newest first.")

(defun notes-app (env)
  "A plain Clack app: POST /notes takes a JSON body, anything else is 415."
  (push (getf env :content-type) *seen*)
  (handler-case
      (let ((text (srv:request-body-text env :require-type "application/json")))
        (list 201 '(:content-type "application/json")
              (list (format nil "{\"stored\":~d}" (length text)))))
    (srv:request-body-error (c)
      (srv:request-body-error-response c))))

(defun short (text)
  (let ((one-line (substitute #\Space #\Newline text)))
    (if (> (length one-line) 70) (concatenate 'string (subseq one-line 0 70) "...") one-line)))

(defun show (label status body expected)
  (out "  ~32a -> ~a ~a~%" label status (short body))
  (check status expected label))

(defun section-wire ()
  (section "3. A plain Clack app on Hunchentoot, real HTTP client"
    (srv:with-server (s #'notes-app :host "127.0.0.1" :port 0)
      (sleep 0.2)
      (let ((url (format nil "http://127.0.0.1:~a/notes" (srv:server-port s))))
        (out "serving ~a~%" url)
        (with-client ()
          (setf *seen* '())
          (multiple-value-call #'show "application/json"
            (post url "{\"text\":\"buy milk\"}" '("content-type" . "application/json")) 201)
          (multiple-value-call #'show "application/json; charset=utf-8"
            (post url "{}" '("content-type" . "application/json; charset=utf-8")) 201)
          (multiple-value-call #'show "text/plain"
            (post url "buy milk" '("content-type" . "text/plain")) 415)
          (multiple-value-call #'show "application/x-www-form-urlencoded"
            (post url "text=buy+milk" '("content-type" . "application/x-www-form-urlencoded")) 415)
          (out "  server saw Content-Type: ~{~s~^, ~}~%" (reverse *seen*)))))))

(defun section-transports ()
  (section "4. The transports that dropped their own check"
    (let ((server (make-instance 'mcp:mcp-server :name "media-type-demo" :version "0.1.0")))
      (srv:with-server (rpc-s (rpc-http:make-rpc-app (lambda (method params)
                                                       (declare (ignore params))
                                                       (format nil "pong from ~a" method)))
                              :host "127.0.0.1" :port 0)
        (srv:with-server (mcp-s (mcp-http:make-mcp-app server) :host "127.0.0.1" :port 0)
          (sleep 0.2)
          (with-client ()
            (let ((rpc-url (format nil "http://127.0.0.1:~a/" (srv:server-port rpc-s)))
                  (mcp-url (format nil "http://127.0.0.1:~a/" (srv:server-port mcp-s)))
                  (ping (rpc:encode-request "ping" nil :id 1))
                  (discover (rpc:encode-request
                             "server/discover"
                             (mcp:json-object
                              "_meta" (mcp:json-object
                                       "io.modelcontextprotocol/protocolVersion" "2026-07-28"
                                       "io.modelcontextprotocol/clientInfo"
                                       (mcp:json-object "name" "demo" "version" "0")
                                       "io.modelcontextprotocol/clientCapabilities"
                                       (mcp:json-object)))
                             :id 1)))
              (out "rpc-backend-http ~a make-rpc-app at ~a~%" (version-of "rpc-backend-http") rpc-url)
              (multiple-value-call #'show "application/json"
                (post rpc-url ping '("content-type" . "application/json")) 200)
              (multiple-value-call #'show "text/plain"
                (post rpc-url ping '("content-type" . "text/plain")) 415)
              (out "rpc-backend-http client (rpc-call, sends application/json): ~s~%"
                   (check (rpc:rpc-call "ping" nil :transport (rpc-http:make-http-rpc-transport :url rpc-url))
                          "pong from ping" "rpc-call"))
              (out "mcp-backend-streamable-http ~a make-mcp-app at ~a~%"
                   (version-of "mcp-backend-streamable-http") mcp-url)
              (flet ((mcp-post (ct)
                       (apply #'post mcp-url discover
                              '("accept" . "application/json")
                              '("mcp-protocol-version" . "2026-07-28")
                              '("mcp-method" . "server/discover")
                              (and ct (list (cons "content-type" ct))))))
                (multiple-value-call #'show "application/json" (mcp-post "application/json") 200)
                (multiple-value-call #'show "text/plain" (mcp-post "text/plain") 415)))))))))

;;; Entry ---------------------------------------------------------------------

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (let ((*compile-verbose* nil) (*compile-print* nil) (*load-verbose* nil))
    (out "http-server-protocol ~a, http-server-backend-hunchentoot ~a, mime-protocol ~a~%"
         (version-of "http-server-protocol") (version-of "http-server-backend-hunchentoot")
         (version-of "mime-protocol"))
    (out "rpc-backend-http ~a, mcp-backend-streamable-http ~a, http-backend-async ~a on event-backend-libuv ~a (~a ~a)~%"
         (version-of "rpc-backend-http") (version-of "mcp-backend-streamable-http")
         (version-of "http-backend-async") (version-of "event-backend-libuv")
         (lisp-implementation-type) (lisp-implementation-version))
    (http-server-backend-hunchentoot:use-hunchentoot-backend)
    (section-predicate)
    (section-condition)
    (section-wire)
    (section-transports))
  (banner "Summary")
  (out "~a checks, ~a mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
