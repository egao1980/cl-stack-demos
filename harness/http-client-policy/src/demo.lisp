(in-package #:harness-demos-http-client-policy)

;;; An in-memory backend: SEND records what a wire backend would write and
;;; answers with canned headers. Everything the protocol does before a
;;; backend sees a request runs for real.

(defclass memory-backend (http-protocol:http-backend)
  ((sent :initform '() :accessor sent)
   (closed :initform 0 :accessor closed-count)
   (answer :initform '() :accessor answer))
  (:default-initargs :name "memory"))

(defmethod http-protocol:send ((backend memory-backend) client request &key)
  (let ((auth (http-protocol:effective-auth client request)))
    (push (list (http-protocol:http-request-url request)
                (and auth (http-protocol:authorization-header-value auth)))
          (sent backend)))
  (let ((headers (make-hash-table :test 'equal)))
    (loop for (name . value) in (answer backend)
          do (setf (gethash name headers) value))
    (make-instance 'http-protocol:http-response :status 200 :headers headers :body "")))

(defmethod http-protocol:backend-close-client ((backend memory-backend) client)
  (declare (ignore client))
  (incf (closed-count backend)))

(defun demo-userinfo (backend)
  (format t "~&1. URL userinfo becomes Basic auth~%")
  (let ((http-protocol:*http-backend* backend))
    (http:get "http://alice:s%3Acret@127.0.0.1:8080/inbox"))
  (destructuring-bind (url authorization) (first (sent backend))
    (assert (string= url "http://127.0.0.1:8080/inbox"))
    (assert (string= authorization "Basic YWxpY2U6czpjcmV0"))
    (format t "   sent ~A~%   Authorization: ~A~%" url authorization)))

(defun demo-request-head (backend)
  (format t "~&2. A header value with CR LF is refused before any backend~%")
  (let* ((before (length (sent backend)))
         (c (handler-case
                (let ((http-protocol:*http-backend* backend))
                  (http:get "http://127.0.0.1:8080/"
                            :headers (list (cons "x-note"
                                                 (format nil "hi~C~CSet-Cookie: admin=1"
                                                         #\Return #\Linefeed)))))
              (http-protocol:http-protocol-error (c) c))))
    (assert (typep c 'http-protocol:http-protocol-error))
    (assert (= before (length (sent backend))))
    (format t "   ~A: ~A~%" (type-of c) c)
    (format t "   check-request-head on a clean head => ~S~%"
            (http-protocol:check-request-head :get "/inbox" '(("x-note" . "hi"))))))

(defun demo-cache-control (backend)
  (format t "~&3. Cache-Control and freshness~%")
  (setf (answer backend) '(("cache-control" . "public, max-age=300, no-cache=\"set-cookie\"")
                           ("age" . "120")))
  (let* ((response (let ((http-protocol:*http-backend* backend))
                     (http:get "http://127.0.0.1:8080/feed")))
         (directives (http-protocol:parse-cache-control
                      (http-protocol:response-header response "cache-control")))
         (fresh (http-protocol:response-freshness response)))
    (assert (= fresh 180))
    (format t "   directives ~S~%   fresh for ~D more seconds~%" directives fresh))
  (setf (answer backend) '(("cache-control" . "no-store")))
  (let ((fresh (http-protocol:response-freshness
                (let ((http-protocol:*http-backend* backend))
                  (http:get "http://127.0.0.1:8080/feed")))))
    (assert (eql fresh 0))
    (format t "   no-store => ~D~%" fresh))
  (setf (answer backend) '()))

(defun demo-cancel-token (backend)
  (format t "~&4. A cancel token on a backend that cannot honour it~%")
  (let* ((http-protocol:*http-backend* backend)
         (token (list :demo-token))
         (response
           (restart-case
               (handler-bind ((http-protocol:unsupported-operation
                                (lambda (c)
                                  (format t "   ~A: ~A~%" (type-of c) c)
                                  (invoke-restart 'send-without-token))))
                 (http:get "http://127.0.0.1:8080/slow" :token token))
             (send-without-token ()
               :report "Send the request without the cancel token."
               (format t "   restart SEND-WITHOUT-TOKEN~%")
               (http:get "http://127.0.0.1:8080/slow")))))
    (assert (= 200 (http-protocol:response-status response)))
    (format t "   backend supports tokens: ~S; sent without it => ~D~%"
            (http-protocol:backend-supports-cancel-token-p backend)
            (http-protocol:response-status response))))

(defun demo-h2c-and-close (backend)
  (format t "~&5. h2c policy and closing a client~%")
  (dolist (case '((:http/2 "http") (:auto "http") (:http/2 "https")))
    (format t "   ~S on ~A:// => prior knowledge ~S~%" (first case) (second case)
            (apply #'http-protocol:http2-prior-knowledge-p case)))
  (let ((http-protocol:*http-backend* backend))
    (http:with-client (client :base-url "http://127.0.0.1:8080/")
      (http:get "status" :client client)))
  (assert (= 1 (closed-count backend)))
  (format t "   http:with-client closed its client (~D close)~%" (closed-count backend)))

(defun run-demos ()
  "Run each http-protocol 0.11.0 demo against the in-memory backend."
  (let ((backend (make-instance 'memory-backend)))
    (demo-userinfo backend)
    (demo-request-head backend)
    (demo-cache-control backend)
    (demo-cancel-token backend)
    (demo-h2c-and-close backend))
  t)
