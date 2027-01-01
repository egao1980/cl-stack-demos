(defpackage #:harness-demos-http-fetch
  (:use #:cl)
  (:local-nicknames (#:hp #:http-protocol)
                    (#:fetch #:http-backend-fetch)
                    (#:bridge #:js-bridge-protocol)
                    (#:json #:json-protocol))
  (:export #:run-demos))
(in-package #:harness-demos-http-fetch)

;;; The application of app.lisp on any Lisp. The loopback bridge plays the browser: it
;;; answers as js/http-fetch.js of http-backend-fetch does.

(defvar *ok* t "NIL once any check fails.")
(defvar *shown* '() "What the application showed on the page, newest first.")
(defvar *emit* nil "What gives http.fetch its results.")

(defvar *cache* nil "The cache mode of the last request to http.fetch.")

(defun check (got want label)
  "Print LABEL and GOT; note a failure when GOT is not EQUAL to WANT."
  (let ((ok (equal got want)))
    (unless ok (setf *ok* nil))
    (format t "  ~:[FAIL~;ok  ~] ~a: ~s~%" ok label got)
    (unless ok (format t "       wanted: ~s~%" want))))

(defun obj (&rest plist)
  "A JSON object: an EQUAL hash table from PLIST."
  (let ((table (make-hash-table :test 'equal)))
    (loop for (key value) on plist by #'cddr
          do (setf (gethash key table) value))
    table))

(defun response ()
  (obj "status" 200 "url" "https://page.example/api"
       "headers" (vector (vector "content-type" "application/json"))))

(defun octets (text)
  "TEXT as the browser sends a body: a list of one octet vector."
  (list (encoding-protocol:encode-to-octets text :encoding :utf-8)))

(defun map-octets ()
  "100000 octets as the server of the page makes them."
  (let ((octets (make-array 100000 :element-type '(unsigned-byte 8))))
    (dotimes (index (length octets) (list octets))
      (setf (aref octets index) (http-fetch-app:map-octet index)))))

(define-condition |NetworkError| (error) ()
  (:report "Failed to fetch. The browser does not say why."))

(defun make-browser ()
  (let ((browser (bridge:make-loopback-bridge)))
    (flet ((define (name function &rest options)
             (apply #'bridge:loopback-register browser name function options)))
      (define "config.get"
        (lambda (args)
          (declare (ignore args))
          (obj "api" (obj "url" "https://page.example") "other" (obj "url" "https://other.example"))))
      (define "console.log" (lambda (args) (declare (ignore args)) :null))
      (define "page.show"
        (lambda (text)
          (format t "    [page] ~a~%" text)
          (push text *shown*)
          :null))
      (define "http.refusedHeaders"
        (lambda (args)
          (remove "host" (map 'vector (lambda (header) (aref header 0)) (gethash "headers" args))
                  :test-not #'string=)))
      (define "http.send"
          (lambda (args)
            (format t "    [browser] ~a ~a~%" (gethash "method" args) (gethash "url" args))
            (when (search "other.example" (gethash "url" args)) (error '|NetworkError|))
            (values (response)
                    (if (search "map.bin" (gethash "url" args))
                        (map-octets)
                        (octets "{\"city\": \"Lisbon\", \"days\": [{\"high\": 17, \"sky\": \"rain\"}, {\"high\": 19, \"sky\": \"clear\"}]}")))))
      (define "http.fetch"
        (lambda (args emit)
          (format t "    [browser] ~a ~a~%" (gethash "method" args) (gethash "url" args))
          (setf *emit* emit
                *cache* (gethash "cache" args)))
        :async t))
    browser))

(defun call (operation)
  "The page calls OPERATION. Return the value of the answer."
  (let ((answer (http-fetch-app:entry (json:encode (obj "kind" "call" "id" 1 "op" operation "args" :null)))))
    (gethash "value" (json:decode answer))))

(defun emit (value &rest options)
  "The browser has a result of http.fetch."
  (apply *emit* value options)
  (bridge:loopback-pump bridge:*js-bridge*))

(defun show-forecast ()
  (format t "1. A JSON document, with a blocking request~%")
  (check (call "forecast") "Lisbon tomorrow: 19 °C, clear" "forecast"))

(defun show-download ()
  (format t "2. A binary body, as octets~%")
  (let ((answer (call "download")))
    (check (search "100000 octets" answer) 0 "its size")
    (check (and (search "as the server sent them" answer) t) t "its octets")))

(defun show-stream ()
  (format t "3. A streamed response: chunks as later messages~%")
  (check (call "departures") "asked" "answered before the response is there")
  (emit (response) :more t)
  (emit :null :octets (octets (format nil "10:05 Porto~%")) :more t)
  (emit :null :octets (octets (format nil "10:20 Faro~%")) :more t)
  (emit (obj "end" t))
  (check (reverse *shown*) '("status 200" "10:05 Porto" "10:20 Faro" "end of the response") "shown"))

(defun show-cancel ()
  (format t "4. The same, canceled after a chunk~%")
  (setf *shown* '())
  (call "departures")
  (emit (response) :more t)
  (emit :null :octets (octets "10:05 Porto") :more t)
  (check (call "stop") "canceled" "stop")
  (check (bridge:pending-calls) '() "nothing waits on the browser")
  (check (search "HTTP-CANCELED" (first *shown*)) 0 "the reader gets http-canceled"))

(defun show-refusals ()
  (format t "5. What the browser refuses, as conditions~%")
  (let ((text (call "other-server")))
    (format t "    ~a~%" text)
    (check (search "HTTP-CONNECTION-ERROR" text) 0 "a server that does not allow the page"))
  (let ((text (call "own-host")))
    (format t "    ~a~%" text)
    (check (search "UNSUPPORTED-OPERATION" text) 0 "a header the browser keeps: nothing was sent"))
  (loop for (label . options) in '((":proxy" :proxy "http://proxy:8080")
                                   (":max-redirects 0" :max-redirects 0)
                                   (":cookies" :cookies (("a" . "1")))
                                   (":want-stream in a blocking request" :want-stream t))
        do (check (handler-case (apply #'http:get "https://page.example/" options)
                    (hp:unsupported-operation (condition)
                      (hp:unsupported-operation-operation condition)))
                  (first options)
                  label))
  (check (hp:response-status
          (handler-bind ((hp:unsupported-operation #'continue))
            (http:get "https://page.example/" :proxy "http://proxy:8080")))
         200
         "CONTINUE sends the request without the option"))

(defun show-cache-modes ()
  "The browser prints the cache mode that reaches it; web-worker-pwa shows what it does."
  (format t "6. The browser's HTTP cache~%")
  (flet ((mode (backend &rest extras)
           (hp:send-async backend (hp:make-http-client backend)
                          (hp:make-http-request :method :get :url "https://page.example/board"
                                                :extras extras))
           *cache*))
    (let ((backend (fetch:make-fetch-backend)))
      (check (mode backend) "default" "no mode: the browser may answer from its cache, offline too")
      (check (mode backend :cache :no-cache) "no-cache" "a mode for one request"))
    (let ((backend (fetch:make-fetch-backend :cache :no-store)))
      (check (mode backend) "no-store" "a mode for the backend")
      (check (mode backend :cache :default) "default" "the request goes before the backend"))
    (handler-bind ((hp:unsupported-operation
                     (lambda (condition)
                       (format t "    ~a: ~a~%" (type-of condition) condition)
                       (continue condition))))
      (check (fetch:fetch-backend-cache (fetch:make-fetch-backend :cache :never)) :default
             "no such mode, and CONTINUE: a backend with the browser's default"))))

(defun run-demos ()
  "Run every section; T when every check passed."
  ;; Operations run in threads, which see global values only.
  (setf *ok* t
        *shown* '()
        bridge:*js-bridge* (make-browser)
        hp:*http-backend* nil
        event-protocol:*event-backend* nil
        event-protocol:*event-loop* nil
        cl-stack-config:*config* nil
        log-protocol:*log-backend* nil)
  (format t "http-backend-fetch ~a, http-protocol ~a, cl-stack-web-worker ~a, ~a ~a~%"
          (asdf:component-version (asdf:find-system "http-backend-fetch"))
          (asdf:component-version (asdf:find-system "http-protocol"))
          (asdf:component-version (asdf:find-system "cl-stack-web-worker"))
          (lisp-implementation-type) (lisp-implementation-version))
  (format t "The loopback bridge plays the browser; the application is src/app.lisp.~%")
  (http-fetch-app:start (asdf:system-relative-pathname "harness-demos-http-fetch" "app.toml"))
  (check (hp:backend-name hp:*http-backend*) "fetch" "start-app chose the HTTP backend")
  (show-forecast)
  (show-download)
  (show-stream)
  (show-cancel)
  (show-refusals)
  (show-cache-modes)
  (format t "~:[SOME CHECKS FAILED~;All checks passed.~]~%" *ok*)
  *ok*)
