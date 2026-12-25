(in-package #:harness-demos-stale-replay)

;;; A stale pooled connection (http-backend-async#77). The origin answers one
;;; request per connection with a keep-alive response, then closes the
;;; socket a moment later, as a server whose idle timeout is shorter than
;;; the client's. The next request on that pooled socket reads EOF before
;;; any response octet.

(defvar *seen* nil "Request lines the origin received, newest first.")
(defvar *seen-lock* (bt:make-lock "seen"))

(defun read-line-crlf (stream)
  (let ((octets (loop for b = (read-byte stream nil nil)
                      until (or (null b) (= b 10))
                      unless (= b 13) collect b)))
    (babel:octets-to-string (coerce octets '(vector (unsigned-byte 8))) :encoding :latin-1)))

(defun read-request (stream)
  "=> the request line, after reading the head and a Content-Length body."
  (let ((line (read-line-crlf stream))
        (length 0))
    (loop for h = (read-line-crlf stream)
          until (string= h "")
          do (when (and (> (length h) 15)
                        (string-equal "content-length:" (subseq h 0 15)))
               (setf length (parse-integer h :start 15))))
    (loop repeat length do (read-byte stream nil nil))
    line))

(defun call-with-origin (fn)
  "Call FN with the port of a loopback origin that answers the first request
   on each connection (keep-alive), then reads the next one and closes the
   connection without an answer."
  (let* ((server (usocket:socket-listen "127.0.0.1" 0 :reuse-address t :backlog 16
                                                      :element-type '(unsigned-byte 8)))
         (port (usocket:get-local-port server))
         (thread
           (bt:make-thread
            (lambda ()
              (ignore-errors
                (loop (let ((c (usocket:socket-accept server)))
                        (ignore-errors
                          (let* ((s (usocket:socket-stream c))
                                 (line (read-request s)))
                            (bt:with-lock-held (*seen-lock*) (push line *seen*))
                            (write-sequence
                             (babel:string-to-octets
                              (format nil "HTTP/1.1 200 OK~C~CContent-Length: 2~C~C~C~Cok"
                                      #\Return #\Newline #\Return #\Newline #\Return #\Newline)
                              :encoding :latin-1)
                             s)
                            (finish-output s)
                            ;; The next request on this connection is read, then
                            ;; dropped unanswered.
                            (let ((next (read-request s)))
                              (when (plusp (length next))
                                (bt:with-lock-held (*seen-lock*)
                                  (push (format nil "~A (dropped)" next) *seen*))))))
                        (ignore-errors (usocket:socket-close c))))))
            :name "demo origin")))
    (unwind-protect (funcall fn port)
      (ignore-errors (usocket:socket-close server))
      (ignore-errors (bt:destroy-thread thread)))))

(defun banner (title)
  (format t "~&~%~72,,,'=A~%== ~A~%~72,,,'=A~%" "" title ""))

(defun outcome (thunk)
  (handler-case (let ((res (funcall thunk)))
                  (format nil "~D ~S" (hp:response-status res)
                          (let ((b (hp:response-body res)))
                            (if (stringp b) b (babel:octets-to-string b :encoding :latin-1)))))
    (hp:http-error (c) (format nil "~S: ~A" (type-of c) c))))

(defun two-requests (backend method client-args)
  "A GET that pools the connection, a pause past the origin's close, then
   METHOD on the pooled (dead) socket. Prints what the client got and what
   the origin saw."
  (setf *seen* nil)
  (call-with-origin
   (lambda (port)
     (let ((client (apply #'hp:make-http-client backend
                          :pool (http-backend-async:make-lru-connection-pool :max-size 4)
                          client-args))
           (url (format nil "http://127.0.0.1:~D/item" port)))
       (format t "  1. GET            => ~A~%" (outcome (lambda () (http:get url :client client))))
       (sleep 0.05)
       (format t "  2. ~6A (stale) => ~A~%" method
               (outcome (lambda ()
                          (if (eq method :post)
                              (http:post url :client client :content "{\"n\":1}")
                              (http:get url :client client)))))
       (sleep 0.1)
       (format t "     origin saw: ~{~A~^, ~}~%"
               (bt:with-lock-held (*seen-lock*) (reverse *seen*)))))))

(defun version-of (system)
  (or (ignore-errors (asdf:component-version (asdf:find-system system))) "?"))

(defun run-demos ()
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (let ((backend (http-backend-async:make-async-backend)))
    (format t "http-protocol ~A, http-backend-async ~A, event-backend-libuv ~A, ~A ~A~%"
            (version-of "http-protocol") (version-of "http-backend-async")
            (version-of "event-backend-libuv")
            (lisp-implementation-type) (lisp-implementation-version))
    (banner "A GET on a stale pooled connection is replayed on a fresh one (default)")
    (two-requests backend :get '())
    (banner "A POST is not replayed by default: the caller sees the failure")
    (two-requests backend :post '())
    (banner "Opt in per client: :retry-stale-non-idempotent t")
    (two-requests backend :post '(:retry-stale-non-idempotent t))
    (banner "Or for every client: http-backend-async:*retry-stale-non-idempotent*")
    (let ((http-backend-async:*retry-stale-non-idempotent* t))
      (two-requests backend :post '()))
    (format t "~&~%Only opt in where a repeated POST is harmless: the server may have~%acted on the first one before it closed the connection.~%~%done~%")))
