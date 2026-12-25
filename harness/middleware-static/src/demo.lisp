;;;; harness-demos-middleware-static: middleware-static 0.2.0 (middleware-protocol#6).
;;;;
;;;; A small web build in a temporary directory, served by STATIC-FILES-APP behind
;;;; HTTP-SERVER-PROTOCOL:SERVE (Hunchentoot) beside a second handler on /ws, the way
;;;; ui-wire's MAKE-WIRE-LISTENER ... :APP mounts an app. Every request is a raw request
;;;; line on an io-socket connection, so hostile targets arrive as written.

(in-package #:harness-demos-middleware-static)

;;; Bookkeeping

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())
(defvar *port* 0)

(defun out (control &rest args) (apply #'format t control args) (finish-output))

(defun banner (title) (out "~&~%== ~a ==~%" title))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn (banner ,title)
          (handler-case (progn ,@body)
            (error (e)
              (push ,title *failed-sections*)
              (out "  SECTION STOPPED: ~a~%" e)))))

(defun version-of (system) (asdf:component-version (asdf:find-system system)))

;;; The tree

(defparameter +secret+ "TOP-SECRET-OUTSIDE-THE-ROOT")
(defparameter +hidden+ "HIDDEN-DOTFILE-CONTENT")
(defparameter +big-size+ 200000)

(defun utf8-octets (string)
  (map '(simple-array (unsigned-byte 8) (*)) #'char-code string))

(defun big-octets ()
  (let ((octets (make-array +big-size+ :element-type '(unsigned-byte 8))))
    (dotimes (i +big-size+ octets) (setf (aref octets i) (mod (* i 31) 251)))))

(defun tree-files ()
  (list (cons "index.html" "<!doctype html><title>shell</title><script src=main.dart.js></script>")
        (cons "main.dart.js" "console.log('shell');")
        (cons "main.dart.wasm" (coerce '(0 97 115 109 1 0 0 0) '(simple-array (unsigned-byte 8) (*))))
        (cons "main.dart.js.map" "{\"version\":3}")
        (cons "flutter_service_worker.js" "self.addEventListener('install', () => {});")
        (cons "manifest.json" "{\"name\":\"shell\"}")
        (cons "assets/index.html" "<!doctype html><title>assets</title>")
        (cons "assets/fonts/Icons.otf" (coerce '(79 84 84 79 0 1) '(simple-array (unsigned-byte 8) (*))))
        (cons "assets/fonts/Roboto.woff2" (coerce '(119 79 70 50) '(simple-array (unsigned-byte 8) (*))))
        (cons "assets/logo.svg" "<svg xmlns='http://www.w3.org/2000/svg'/>")
        (cons "big.bin" (big-octets))
        (cons ".env" +hidden+)))

(defun write-file (directory name content)
  (let ((path (apply #'pl:join directory (uiop:split-string name :separator "/"))))
    (pl:mkdir (pl:parent path))
    (pl:write-bytes path (if (stringp content) (utf8-octets content) content))
    path))

(defun make-tree ()
  "A new temporary directory: BASE/www is the root, BASE/secret.txt lies beside it.
→ (values root base)."
  (let* ((base (pl:make-temp-directory))
         (root (pl:join base "www")))
    (pl:mkdir root)
    (loop for (name . content) in (tree-files) do (write-file root name content))
    (write-file base "secret.txt" +secret+)
    (values root base)))

;;; The site

(defvar *refusals* '())
(defvar *refusals-lock* (bt2:make-lock :name "refusals"))

(defun take-refusals ()
  (bt2:with-lock-held (*refusals-lock*)
    (prog1 (reverse *refusals*) (setf *refusals* '()))))

(defun cache-control (name)
  "Per file: the entry page and the service worker are revalidated, the rest is kept."
  (if (member name '("index.html" "flutter_service_worker.js") :test #'string=)
      "no-cache"
      "public, max-age=31536000, immutable"))

(defun site-app (root)
  "/ws is another handler's; every other path goes to the static app. Refusals are
logged by a HANDLER-BIND and go on (the condition is signalled, not an error)."
  (let ((files (static:static-files-app root :cache-control #'cache-control)))
    (lambda (env)
      (if (equal (getf env :path-info) "/ws")
          '(200 (:content-type "text/plain") ("the wire lives here"))
          (handler-bind ((static:static-request-refused
                           (lambda (c)
                             (bt2:with-lock-held (*refusals-lock*)
                               (push (static:static-request-refused-reason c) *refusals*)))))
            (funcall files env))))))

;;; A raw HTTP/1.1 exchange

(defun read-to-end (stream)
  (let ((buffer (make-array 65536 :element-type '(unsigned-byte 8)))
        (parts '()))
    (loop for n = (read-sequence buffer stream)
          do (push (subseq buffer 0 n) parts)
          while (= n (length buffer)))
    (apply #'concatenate '(vector (unsigned-byte 8)) (nreverse parts))))

(defun crlf (&rest lines)
  (format nil "~{~a~c~c~}~c~c" (loop for l in lines append (list l #\Return #\Newline))
          #\Return #\Newline))

(defstruct reply status headers body)

(defun ask (target &key (method "GET") headers)
  "One request for TARGET, sent as written, on its own connection. → REPLY (body: a
Latin-1 string of what followed the head)."
  (let* ((text (apply #'crlf (format nil "~a ~a HTTP/1.1" method target)
                      "Host: 127.0.0.1" "Connection: close" headers))
         (stream (io-socket:socket-connect "127.0.0.1" *port* :connect-timeout 10
                                                              :read-timeout 10
                                                              :write-timeout 10))
         (octets (unwind-protect
                      (progn (write-sequence (utf8-octets text) stream)
                             (finish-output stream)
                             (read-to-end stream))
                   (close stream)))
         (all (map 'string #'code-char octets))
         (end (or (search (coerce '(#\Return #\Newline #\Return #\Newline) 'string) all)
                  (length all)))
         (lines (uiop:split-string (remove #\Return (subseq all 0 end))
                                   :separator (string #\Newline))))
    (make-reply :status (parse-integer (first lines) :start 9 :end 12)
                :headers (loop for line in (rest lines)
                               for colon = (position #\: line)
                               when colon
                                 collect (cons (string-downcase (subseq line 0 colon))
                                               (string-trim " " (subseq line (1+ colon)))))
                :body (subseq all (min (length all) (+ end 4))))))

(defun header (reply name) (cdr (assoc name (reply-headers reply) :test #'string=)))

(defun leak-p (reply)
  (or (search +secret+ (reply-body reply)) (search +hidden+ (reply-body reply))))

;;; 1. Types and cache headers

(defun demo-types ()
  (out "  ~28a ~3a  ~34a ~a~%" "path" "" "Content-Type" "Cache-Control")
  (loop for (path type cache)
          in '(("/" "text/html; charset=utf-8" "no-cache")
               ("/main.dart.js" "text/javascript; charset=utf-8" "public, max-age=31536000, immutable")
               ("/main.dart.wasm" "application/wasm" "public, max-age=31536000, immutable")
               ("/main.dart.js.map" "application/json; charset=utf-8" "public, max-age=31536000, immutable")
               ("/flutter_service_worker.js" "text/javascript; charset=utf-8" "no-cache")
               ("/manifest.json" "application/json; charset=utf-8" "public, max-age=31536000, immutable")
               ("/assets/fonts/Icons.otf" "font/otf" "public, max-age=31536000, immutable")
               ("/assets/fonts/Roboto.woff2" "font/woff2" "public, max-age=31536000, immutable")
               ("/assets/logo.svg" "image/svg+xml; charset=utf-8" "public, max-age=31536000, immutable"))
        do (let ((r (ask path)))
             (out "  ~28a ~3d  ~34a ~a~%" path (reply-status r)
                  (header r "content-type") (header r "cache-control"))
             (check (reply-status r) 200 path)
             (check (header r "content-type") type (format nil "~a type" path))
             (check (header r "cache-control") cache (format nil "~a cache" path))
             (check (header r "x-content-type-options") "nosniff" (format nil "~a nosniff" path)))))

;;; 2. Validators

(defun demo-validators ()
  (let* ((first (ask "/main.dart.js"))
         (etag (header first "etag"))
         (again (ask "/main.dart.js" :headers (list (format nil "If-None-Match: ~a" etag))))
         (other (ask "/main.dart.js" :headers '("If-None-Match: \"something-else\"")))
         (head (ask "/big.bin" :method "HEAD")))
    (out "  GET /main.dart.js                    → ~d, ETag ~a~%" (reply-status first)
         (if (and etag (= (length etag) 66)) "a quoted SHA-256 (64 hex digits)" etag))
    (out "  Last-Modified present: ~:[no~;yes~], Accept-Ranges: ~a~%"
         (header first "last-modified") (header first "accept-ranges"))
    (out "  GET with If-None-Match: <that ETag>  → ~d, ~d body octets~%"
         (reply-status again) (length (reply-body again)))
    (out "  GET with If-None-Match: another tag  → ~d~%" (reply-status other))
    (out "  HEAD /big.bin                        → ~d, Content-Length ~a, ~d body octets~%"
         (reply-status head) (header head "content-length") (length (reply-body head)))
    (check (length etag) 66 "etag length")
    (check (reply-status again) 304 "304")
    (check (length (reply-body again)) 0 "304 body")
    (check (header again "etag") etag "304 etag")
    (check (reply-status other) 200 "other tag")
    (check (reply-status head) 200 "head")
    (check (header head "content-length") (princ-to-string +big-size+) "head length")
    (check (length (reply-body head)) 0 "head body")))

;;; 3. Ranges

(defun demo-ranges ()
  (let* ((big (big-octets))
         (whole (ask "/big.bin"))
         (part (ask "/big.bin" :headers '("Range: bytes=100000-100009")))
         (tail (ask "/big.bin" :headers '("Range: bytes=-5")))
         (past (ask "/big.bin" :headers '("Range: bytes=999999-"))))
    (flet ((slice (start end) (map 'string #'code-char (subseq big start end))))
      (out "  GET /big.bin                  → ~d, ~d octets (streamed in 64 KiB chunks), content ~:[differs~;matches~]~%"
           (reply-status whole) (length (reply-body whole))
           (string= (reply-body whole) (slice 0 +big-size+)))
      (out "  Range: bytes=100000-100009    → ~d, Content-Range ~a, ~d octets~%"
           (reply-status part) (header part "content-range") (length (reply-body part)))
      (out "  Range: bytes=-5               → ~d, Content-Range ~a~%"
           (reply-status tail) (header tail "content-range"))
      (out "  Range: bytes=999999-          → ~d, Content-Range ~a~%"
           (reply-status past) (header past "content-range"))
      (check (string= (reply-body whole) (slice 0 +big-size+)) t "whole" :test #'eq)
      (check (reply-status part) 206 "206")
      (check (header part "content-range") "bytes 100000-100009/200000" "content-range")
      (check (string= (reply-body part) (slice 100000 100010)) t "range octets" :test #'eq)
      (check (string= (reply-body tail) (slice 199995 200000)) t "suffix octets" :test #'eq)
      (check (reply-status past) 416 "416")
      (check (header past "content-range") "bytes */200000" "416 content-range"))))

;;; 4. Directories, methods, the other handler

(defun demo-directories ()
  (let ((redirect (ask "/assets"))
        (index (ask "/assets/"))
        (fonts (ask "/assets/fonts/"))
        (post (ask "/index.html" :method "POST" :headers '("Content-Length: 0")))
        (wire (ask "/ws")))
    (out "  GET /assets          → ~d, Location ~a~%" (reply-status redirect) (header redirect "location"))
    (out "  GET /assets/         → ~d (its index.html)~%" (reply-status index))
    (out "  GET /assets/fonts/   → ~d (no index file, never a listing)~%" (reply-status fonts))
    (out "  POST /index.html     → ~d, Allow ~a~%" (reply-status post) (header post "allow"))
    (out "  GET /ws              → ~d (the other handler on the same listener)~%" (reply-status wire))
    (check (reply-status redirect) 308 "308")
    (check (header redirect "location") "/assets/" "location")
    (check (reply-status index) 200 "index")
    (check (reply-status fonts) 404 "no listing")
    (check (reply-status post) 405 "405")
    (check (header post "allow") "GET, HEAD" "allow")
    (check (reply-status wire) 200 "wire")
    (check (not (null (search "the wire lives here" (reply-body wire)))) t "wire body")))

;;; 5. Refusals

(defparameter +hostile+
  '(("/../secret.txt" :traversal "a .. segment")
    ("/%2e%2e/secret.txt" :traversal ".. escaped")
    ("/assets/%2e%2e/%2e%2e/secret.txt" :traversal ".. escaped, deeper")
    ("/..%2fsecret.txt" :traversal "an escaped slash")
    ("/..%5csecret.txt" :traversal "an escaped backslash")
    ("/assets//logo.svg" :traversal "an empty segment")
    ("/C:/Windows/win.ini" :traversal "a drive")
    ("/index.html::$DATA" :traversal "a stream suffix")
    ("/index.html." :traversal "a trailing dot")
    ("/index.html%20" :traversal "a trailing space")
    ("/%252e%252e/secret.txt" nil "escaped twice: decoded once, a name that does not exist")
    ("/index.html%00" :malformed "a NUL")
    ("/%zz" :malformed "a bad escape")
    ("/%c0%ae%c0%ae/secret.txt" :malformed "overlong UTF-8")
    ("/.env" :policy "a hidden name")
    ("/.git/config" :policy "a hidden directory")))

(defun demo-refusals ()
  (take-refusals)
  (out "  ~36a ~6a ~12a ~a~%" "request target" "status" "refusal" "why")
  (loop for (target reason why) in +hostile+
        do (let* ((r (ask target))
                  (seen (take-refusals)))
             (out "  ~36a ~6d ~12a ~a~%" target (reply-status r)
                  (if seen (format nil "~{~(~s~)~^ ~}" seen) "-") why)
             (check (reply-status r) 404 target)
             (check (leak-p r) nil (format nil "~a leak" target))
             (check seen (and reason (list reason)) (format nil "~a reason" target))))
  (when (uiop:os-windows-p)
    (out "  on Windows a name may also mean something else than the entry it spells; refused as an alias:~%")
    (loop for (target why) in '(("/INDEX.HTML" "another case of a file that is there")
                                ("/nul.txt" "a device name")
                                ("/index.*" "a wildcard, in no file's name"))
          do (let* ((r (ask target))
                    (seen (take-refusals)))
               (out "  ~36a ~6d ~12a ~a~%" target (reply-status r)
                    (if seen (format nil "~{~(~s~)~^ ~}" seen) "-") why)
               (check (reply-status r) 404 target)
               (check (leak-p r) nil (format nil "~a leak" target))
               (check seen '(:alias) (format nil "~a reason" target)))))
  (let ((ok (ask "/index.html")))
    (out "  after all that, GET /index.html → ~d~%" (reply-status ok))
    (check (reply-status ok) 200 "still serving")))

;;; 6. The policy's explanation; options and STORE-VALUE

(defun clack-request (uri)
  (make-instance 'mwc:clack-request
                 :env (list :request-method :get :request-uri uri :path-info uri
                            :url-scheme "http" :server-name "127.0.0.1" :server-port *port*
                            :headers (make-hash-table :test #'equal))))

(defun demo-policy (root)
  (let* ((handler (make-instance 'static:static-files-handler :static-root root))
         (open (make-instance 'static:static-files-handler :static-root root :static-hidden t))
         (hidden (static:static-files-decision handler (clack-request "/.env")))
         (shown (static:static-files-decision open (clack-request "/.env")))
         (plain (static:static-files-decision handler (clack-request "/assets/logo.svg"))))
    (out "  /assets/logo.svg : name ~s, allowed ~:[no~;yes~]~%"
         (static:static-decision-name plain) (static:static-decision-allowed-p plain))
    (out "  /.env            : allowed ~:[no~;yes~], refusal ~(~s~)~%"
         (static:static-decision-allowed-p hidden) (static:static-decision-refusal hidden))
    (out "  explain-static-files for /.env:~%~{    ~a~%~}"
         (uiop:split-string (string-trim '(#\Newline #\Space)
                                         (or (static:explain-static-files handler (clack-request "/.env"))
                                             "(none)"))
                            :separator (string #\Newline)))
    (out "  /.env with :static-hidden t : allowed ~:[no~;yes~]~%"
         (static:static-decision-allowed-p shown))
    (check (static:static-decision-allowed-p plain) t "plain allowed" :test #'eq)
    (check (static:static-decision-refusal hidden) :policy "hidden refusal")
    (check (not (null (static:static-decision-allowed-p shown))) t "shown")))

(defun demo-options (root)
  (let ((seen '()))
    (handler-case (static:static-files-app root :etag :md5)
      (static:static-option-error (c)
        (out "  (static-files-app root :etag :md5) signals ~a:~%    ~a~%"
             (type-of c) (remove #\Newline (princ-to-string c)))
        (check (static:static-option-error-option c) :static-etag "option")))
    (let* ((app (handler-bind ((static:static-option-error
                                 (lambda (c)
                                   (push (static:static-option-error-option c) seen)
                                   (store-value :stat c))))
                  (static:static-files-app root :etag :md5)))
           (response (funcall app (list :request-method :get :request-uri "/main.dart.js"
                                        :path-info "/main.dart.js"
                                        :headers (make-hash-table :test #'equal))))
           (etag (getf (second response) :etag)))
      (out "  with a HANDLER-BIND that calls (store-value :stat): the app is made; option stored for ~(~s~)~%"
           (first seen))
      (out "  its ETag is the weak stat form: ~:[no~;yes~] (~a…)~%"
           (and (stringp etag) (uiop:string-prefix-p "W/\"" etag))
           (and (stringp etag) (subseq etag 0 (min 3 (length etag)))))
      (check seen '(:static-etag) "store-value ran once")
      (check (first response) 200 "stat app serves")
      (check (and (stringp etag) (uiop:string-prefix-p "W/\"" etag)) t "weak etag" :test #'eq))))

;;; Entry

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (take-refusals)
  (let ((*print-pretty* nil))
    (out "middleware-static ~a on middleware-protocol ~a, middleware-backend-clack ~a,~%"
         (version-of "middleware-static") (version-of "middleware-protocol")
         (version-of "middleware-backend-clack"))
    (out "cl-stack-pathlib ~a, mime-protocol ~a, policy-protocol ~a,~%"
         (version-of "cl-stack-pathlib") (version-of "mime-protocol") (version-of "policy-protocol"))
    (out "http-server-protocol ~a + hunchentoot backend ~a, io-socket ~a~%"
         (version-of "http-server-protocol") (version-of "http-server-backend-hunchentoot")
         (version-of "io-socket"))
    (out "(~a ~a, ~a)~%" (lisp-implementation-type) (lisp-implementation-version)
         (software-type))
    (multiple-value-bind (root base) (make-tree)
      (unwind-protect
           (progn
             (srv:with-server (server (site-app root) :host "127.0.0.1" :port 0)
               (setf *port* (srv:server-port server))
               (out "serving a temporary directory of ~d files on 127.0.0.1 (a port the system chose, Hunchentoot)~%"
                    (length (tree-files)))
               (section "1. Media types and cache headers of a web build" (demo-types))
               (section "2. ETag, 304, HEAD" (demo-validators))
               (section "3. Byte ranges: 206 and 416" (demo-ranges))
               (section "4. Directories, other methods, the handler beside it" (demo-directories))
               (section "5. Hostile request targets: 404, nothing leaked, STATIC-REQUEST-REFUSED seen by HANDLER-BIND"
                 (demo-refusals)))
             (out "~&~%server stopped~%")
             (section "6. The decision is a policy: STATIC-FILES-DECISION, EXPLAIN-STATIC-FILES"
               (demo-policy root))
             (section "7. STATIC-OPTION-ERROR and its STORE-VALUE restart" (demo-options root)))
        (pl:rmtree base)))
    (banner "Summary")
    (out "~d checks, ~d mismatches~@[, sections stopped on an error: ~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (and (zerop *mismatches*) (null *failed-sections*))))
