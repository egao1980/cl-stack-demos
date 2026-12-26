(in-package #:harness-demos-http-server-errors)

;;; What the server does with a request that is not what it claims:
;;; a body that stops arriving (http-server-protocol 0.14.0, #132) and the
;;; host name the app gets (#134, #108).

(defvar *request-server* nil "The server REQUEST-APP runs in.")

(defun request-app (env)
  "/read: read the body, answer its length.  /read-own: the same with an answer
of our own for a body that stopped.  Else: the host the request is for."
  (flet ((text (status string)
           (list status '(:content-type "text/plain") (list string))))
    (cond
      ((string= (getf env :path-info) "/read")
       (text 200 (format nil "~D octets" (length (srv:request-body-octets env)))))
      ((string= (getf env :path-info) "/read-own")
       (handler-case
           (text 200 (format nil "~D octets" (length (srv:request-body-octets env))))
         (srv:request-body-timeout (c)
           (text (srv:request-body-error-status c) "the app says: send it again"))))
      (t (text 200 (format nil "server-name=~A server-port=~A host=~A"
                           (getf env :server-name)
                           (if (eql (getf env :server-port) (srv:server-port *request-server*))
                               "the listener's"
                               (getf env :server-port))
                           (gethash "host" (getf env :headers))))))))

(defun call-with-request-server (backend thunk &rest serve-args)
  "Call THUNK with the port of a server running REQUEST-APP on BACKEND."
  (let ((server (apply #'srv:serve #'request-app :host "127.0.0.1" :port 0
                       :log (make-broadcast-stream) :backend backend serve-args)))
    ;; the app runs in the server's threads: a global value
    (setf *request-server* server)
    (unwind-protect (funcall thunk (srv:server-port server))
      (srv:stop server))))

(defun request-text (line host &key (more "") (body ""))
  (format nil "~A HTTP/1.1~AHost: ~A~A~A~A~A" line +crlf+ host +crlf+ more +crlf+ body))

(defun show-h1 (label port request)
  (multiple-value-bind (text closed-p) (raw-exchange port request :timeout 4)
    (let ((reply (parse-h1 text closed-p)))
      (format t "    ~36A ~A~@[ ~S~]~:[~; | closed~]~%" label
              (getf reply :status)
              (and (plusp (length (getf reply :body))) (getf reply :body))
              closed-p))))

(defun stopped-body-demo ()
  (section 11 "A request body that stops arriving: 3 of 10 octets, read timeout 1 s")
  (loop for (name backend)
          in (list (list "hunchentoot" (http-server-backend-hunchentoot:make-hunchentoot-backend
                                        :read-timeout 1))
                   (list "async" (http-server-backend-async:make-async-backend :read-timeout 1))
                   (list "http2, cleartext listener, HTTP/1.1"
                         (http-server-backend-http2:make-http2-server-backend :read-timeout 1)))
        do (format t "  ~A~%" name)
           (call-with-request-server
            backend
            (lambda (port)
              (dolist (path '("/read" "/read-own"))
                (show-h1 (format nil "PUT ~A" path) port
                         (request-text (format nil "PUT ~A" path) "localhost"
                                       :more (format nil "Content-Length: 10~A" +crlf+)
                                       :body "abc")))))))

(defun host-demo (cert key)
  (section 12 "The host the app gets")
  (let ((close (format nil "Connection: close~A" +crlf+)))
    (loop for (name backend strict)
            in (list (list "hunchentoot" (http-server-backend-hunchentoot:make-hunchentoot-backend))
                     (list "woo" (http-server-backend-woo:make-woo-backend))
                     (list "async" (http-server-backend-async:make-async-backend) t)
                     (list "http2, cleartext listener, HTTP/1.1"
                           (http-server-backend-http2:make-http2-server-backend) t))
          do (format t "  ~A~%" name)
             (call-with-request-server
              backend
              (lambda (port)
                (show-h1 "GET /, Host: a.example:81" port
                         (request-text "GET /" "a.example:81" :more close))
                (when strict
                  (show-h1 "GET http://b.example/, Host: a.example" port
                           (request-text "GET http://b.example/" "a.example" :more close))
                  (show-h1 "GET /, Host: user@a.example" port
                           (request-text "GET /" "user@a.example" :more close)))))))
  (format t "  http2 over TLS~%")
  (call-with-request-server
   (http-server-backend-http2:make-http2-server-backend)
   (lambda (port)
     (let ((reply (h2-get port "/")))
       (format t "    ~36A ~A ~S~%" "GET /, :authority, no host field"
               (getf reply :status) (getf reply :body))))
   :ssl-cert cert :ssl-key key))
