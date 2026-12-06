(in-package #:harness-demos-http-server-errors)

;;; Loopback clients.  HTTP/1.1: a raw socket, so the chunk framing and the
;;; closed connection are visible.  HTTP/2: zellerin's http2 client over TLS.

(defun free-port ()
  (let* ((sock (usocket:socket-listen "127.0.0.1" 0 :reuseaddress t))
         (port (usocket:get-local-port sock)))
    (usocket:socket-close sock)
    port))

(defun count-of (needle haystack)
  (loop with n = 0
        for start = 0 then (+ pos (length needle))
        for pos = (search needle haystack :start2 start)
        while pos do (incf n)
        finally (return n)))

(defun crlf-escape (text)
  "TEXT with CR and LF shown as \\r and \\n."
  (with-output-to-string (out)
    (loop for c across text
          do (case c
               (#\Return (write-string "\\r" out))
               (#\Newline (write-string "\\n" out))
               (t (write-char c out))))))

(defun call-with-timeout (seconds thunk)
  "THUNK's value, run in a thread; :TIMEOUT after SECONDS."
  (let* ((result :timeout)
         (thread (bt2:make-thread
                  (lambda () (setf result (funcall thunk)))
                  :name "demo client")))
    (loop with deadline = (+ (get-internal-real-time)
                             (* seconds internal-time-units-per-second))
          while (and (bt2:thread-alive-p thread)
                     (< (get-internal-real-time) deadline))
          do (sleep 0.02))
    result))

;;; ---------------------------------------------------------------- HTTP/1.1

(defparameter +crlf+ (format nil "~c~c" #\Return #\Newline))

(defparameter +last-chunk+
  (format nil "~c~c0~c~c~c~c" #\Return #\Newline #\Return #\Newline #\Return #\Newline)
  "CRLF ending the previous chunk, then the 0-length chunk and the empty trailer.")

(defun get-request (path &key close)
  (concatenate 'string "GET " path " HTTP/1.1" +crlf+
               "Host: 127.0.0.1" +crlf+
               (if close (concatenate 'string "Connection: close" +crlf+) "")
               +crlf+))

(defun raw-exchange (port request &key (timeout 3) until)
  "Send REQUEST on a fresh connection to PORT, read the reply.
Stops at EOF, after TIMEOUT seconds, or when UNTIL (a function of the text so
far) is true.  Returns (values text closed-by-server-p)."
  (let* ((sock (usocket:socket-connect "127.0.0.1" port
                                       :element-type '(unsigned-byte 8)
                                       :timeout timeout))
         (stream (usocket:socket-stream sock))
         (lock (bt2:make-lock))
         (out (make-array 0 :element-type '(unsigned-byte 8)
                            :adjustable t :fill-pointer 0))
         (closed-p nil)
         (deadline (+ (get-internal-real-time)
                      (* timeout internal-time-units-per-second))))
    (flet ((text () (bt2:with-lock-held (lock) (map 'string #'code-char out))))
      (unwind-protect
           (progn
             (write-sequence (map '(vector (unsigned-byte 8)) #'char-code request)
                             stream)
             (finish-output stream)
             (let ((reader
                     (bt2:make-thread
                      (lambda ()
                        (loop for byte = (handler-case (read-byte stream nil :eof)
                                           (error () :eof))
                              until (eq byte :eof)
                              do (bt2:with-lock-held (lock)
                                   (vector-push-extend byte out))
                              finally (setf closed-p t)))
                      :name "raw reader")))
               (loop while (and (bt2:thread-alive-p reader)
                                (< (get-internal-real-time) deadline)
                                (not (and until (funcall until (text)))))
                     do (sleep 0.02))
               (values (text) closed-p)))
        (ignore-errors (usocket:socket-close sock))))))

(defun head-end (text)
  (let ((pos (search (concatenate 'string +crlf+ +crlf+) text)))
    (and pos (+ pos 4))))

(defun header-value (text name)
  "Value of header NAME in the head of TEXT, or NIL."
  (let* ((end (or (head-end text) (length text)))
         (key (concatenate 'string +crlf+ name ": "))
         (pos (search key text :end2 end :test #'char-equal)))
    (when pos
      (let ((start (+ pos (length key))))
        (subseq text start (search +crlf+ text :start2 start))))))

(defun parse-h1 (text closed-p)
  "Plist describing an HTTP/1.1 reply."
  (let* ((end (head-end text))
         (body (if end (subseq text end) ""))
         (cl (header-value text "Content-Length")))
    (list :status (and (> (length text) 12) (string= "HTTP/1.1 " text :end2 9)
                       (parse-integer text :start 9 :end 12 :junk-allowed t))
          :status-lines (count-of "HTTP/1.1 " text)
          :chunked (equalp (header-value text "Transfer-Encoding") "chunked")
          :content-length (and cl (parse-integer cl :junk-allowed t))
          :body body
          :last-chunk (and (search +last-chunk+ text) t)
          :closed closed-p)))

(defun h1-get (port path &key close until (timeout 3))
  (multiple-value-bind (text closed-p)
      (raw-exchange port (get-request path :close close) :until until :timeout timeout)
    (parse-h1 text closed-p)))

;;; ---------------------------------------------------------------- HTTP/2

;;; The http2 client's own entry points are exported; GET-RESULT,
;;; PRESENT-RESULT and GET-CODE are internal to it (third party, zellerin).

(defun h2-connect (port)
  "A fresh HTTP/2 connection over TLS to 127.0.0.1:PORT (SNI localhost,
certificate not verified: it is a throwaway one)."
  (make-instance 'http2/client:vanilla-client-connection
                 :network-stream (http2/client:connect-to-tls-server
                                  "127.0.0.1" :port port :sni "localhost")))

(defun h2-close (connection)
  (ignore-errors (http2/core::send-go-away-no-error connection "done"))
  (ignore-errors (close (http2/core:get-network-stream connection))))

(defun h2-request (connection port path)
  "GET PATH on CONNECTION.  A plist: :OUTCOME is :END-STREAM (complete
response), :RESET (RST_STREAM received, :CODE its error name) or :ERROR."
  (handler-bind ((warning #'muffle-warning))
    (handler-case
        (progn
          (http2/client:fetch-resource
           connection (format nil "https://localhost:~D~A" port path) nil)
          (list :outcome :no-end))
      (http2/client:client-done (c)
        (multiple-value-bind (body code headers)
            (http2/client::present-result (http2/client::get-result c))
          (list :outcome :end-stream :status code :headers headers
                :body (if (stringp body) body (map 'string #'code-char (or body #()))))))
      (http2/core:http-stream-error-received (e)
        (list :outcome :reset
              :code (substitute #\_ #\- (string-trim "+" (symbol-name (http2/core::get-error-name
                                                    (http2/core::get-code e)))))))
      (error (e)
        (list :outcome :error :error (remove #\Newline (princ-to-string e)))))))

(defun h2-get (port path &key then-ok (timeout 5))
  "GET PATH on a fresh connection; with THEN-OK, GET /ok on the same connection
next.  (values first-reply second-reply-or-nil)."
  (let ((replies
          (call-with-timeout
           timeout
           (lambda ()
             (handler-case
                 (let ((conn (h2-connect port)))
                   (unwind-protect
                        (let* ((first (h2-request conn port path))
                               (second (and then-ok (h2-request conn port "/ok"))))
                          (list first second))
                     (h2-close conn)))
               (error (e)
                 (list (list :outcome :error
                             :error (remove #\Newline (princ-to-string e)))
                       nil)))))))
    (if (eq replies :timeout)
        (values (list :outcome :timeout) (and then-ok (list :outcome :timeout)))
        (values-list replies))))
