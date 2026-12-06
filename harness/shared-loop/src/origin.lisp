;;;; Loopback servers for the demo:
;;;; - the main origin: a Clack app served by Hunchentoot through
;;;;   http-server-protocol, counting requests, requests in progress (peak) and
;;;;   the client connections it saw (remote address and port);
;;;; - a TLS origin that answers with a close-delimited body and drops the TCP
;;;;   connection without a close_notify (a ragged EOF);
;;;; - a recording HTTP proxy for the IPv6 Host check.

(in-package #:harness-demos-shared-loop)

;;; Main origin ------------------------------------------------------------------

(defvar *stats-lock* (bt:make-lock "origin stats"))
(defvar *requests* 0)
(defvar *active* 0)
(defvar *peak* 0)
(defvar *connections* (make-hash-table :test #'equal)
  "\"addr:port\" of every client connection a request came in on.")
(defvar *stopping* nil "True while the server shuts down: /hang returns.")

(defun reset-stats ()
  (bt:with-lock-held (*stats-lock*)
    (setf *requests* 0 *active* 0 *peak* 0)
    (clrhash *connections*)))

(defun stats ()
  "→ (values requests connections peak)."
  (bt:with-lock-held (*stats-lock*)
    (values *requests* (hash-table-count *connections*) *peak*)))

(defun note-start (env)
  (bt:with-lock-held (*stats-lock*)
    (incf *requests*)
    (setf *peak* (max *peak* (incf *active*)))
    (setf (gethash (format nil "~a:~a" (getf env :remote-addr) (getf env :remote-port))
                   *connections*)
          t)))

(defun note-end ()
  (bt:with-lock-held (*stats-lock*) (decf *active*)))

(defun query-int (env name default)
  "Integer NAME=… from ENV's query string, else DEFAULT."
  (let* ((qs (or (getf env :query-string) ""))
         (key (concatenate 'string name "="))
         (at (search key qs)))
    (if (and at (or (zerop at) (char= #\& (char qs (1- at)))))
        (or (parse-integer qs :start (+ at (length key)) :junk-allowed t) default)
        default)))

(defun text (status string)
  (list status
        (list :content-type "text/plain"
              :content-length (length (babel:string-to-octets string)))
        (list string)))

(defun origin-app (env)
  "/ok?ms=N: \"ok\" after N ms. /hang?s=N: \"late\" after N s (or at shutdown).
/stream?n=N&gap=MS: N lines \"data: i\", MS ms apart, as a streamed body."
  (let ((path (getf env :path-info)))
    (cond
      ((string= path "/stream")
       (note-start env)
       (let ((n (query-int env "n" 5))
             (gap (query-int env "gap" 100)))
         (lambda (responder)
           (unwind-protect
                (let ((writer (funcall responder
                                       (list 200 (list :content-type "text/event-stream")))))
                  (dotimes (i n)
                    (sleep (/ gap 1000.0))
                    (funcall writer (format nil "data: ~d~%" i)))
                  (funcall writer nil :close t))
             (note-end)))))
      (t
       (note-start env)
       (unwind-protect
            (cond
              ((string= path "/ok")
               (let ((ms (query-int env "ms" 0)))
                 (when (plusp ms) (sleep (/ ms 1000.0)))
                 (text 200 "ok")))
              ((string= path "/hang")
               (let ((end (+ (get-internal-real-time)
                             (* (query-int env "s" 3) internal-time-units-per-second))))
                 (loop until (or *stopping* (>= (get-internal-real-time) end))
                       do (sleep 0.02))
                 (text 200 "late")))
              (t (text 404 "no such path")))
         (note-end))))))

;;; TLS origin with a ragged EOF -----------------------------------------------------

(defun cert-file (name)
  (namestring (asdf:system-relative-pathname "harness-demos-shared-loop"
                                             (format nil "certs/~a" name))))

(defun read-head (stream)
  "Read an HTTP request head from octet STREAM; → its lines (strings)."
  (let ((lines '()) (line (make-array 0 :element-type '(unsigned-byte 8)
                                        :adjustable t :fill-pointer 0)))
    (loop for byte = (read-byte stream nil nil)
          while byte
          do (if (= byte 10)
                 (let ((s (string-right-trim '(#\Return)
                                             (babel:octets-to-string
                                              (coerce line '(simple-array (unsigned-byte 8) (*)))
                                              :encoding :latin-1))))
                   (when (string= s "") (return))
                   (push s lines)
                   (setf (fill-pointer line) 0))
                 (vector-push-extend byte line)))
    (nreverse lines)))

(defun write-text (stream string)
  (write-sequence (babel:string-to-octets string :encoding :utf-8) stream)
  (force-output stream))

(defparameter +ragged-body+
  (format nil "data: one~%~%data: two~%~%data: three~%~%"))

(defun call-with-ragged-tls-origin (fn)
  "Serve HTTPS on 127.0.0.1 (certs/origin.crt): each answer is HTTP/1.0 200
with no Content-Length (a close-delimited body), then the TCP connection is
dropped without a TLS close_notify. Calls FN with the port."
  (let* ((listener (usocket:socket-listen "127.0.0.1" 0 :reuseaddress t
                                                        :element-type '(unsigned-byte 8)
                                                        ;; usocket's default backlog is 5: 8 TLS
                                                        ;; connects at once from 4 I/O threads
                                                        ;; overflowed it (ECONNRESET)
                                                        :backlog 64))
         (port (usocket:get-local-port listener))
         (crt (cert-file "origin.crt"))
         (key (cert-file "origin.key"))
         (threads '())
         (acceptor
           (bt:make-thread
            (lambda ()
              (loop
                (let ((c (handler-case (usocket:socket-accept
                                        listener :element-type '(unsigned-byte 8))
                           (error () (return)))))
                  (push (bt:make-thread
                         (lambda ()
                           (unwind-protect
                                (ignore-errors
                                 (let ((s (cl+ssl:make-ssl-server-stream
                                           (usocket:socket-stream c)
                                           :certificate crt
                                           :key key)))
                                   (read-head s)
                                   (write-text s (format nil "HTTP/1.0 200 OK~c~cContent-Type: text/event-stream~c~c~c~c"
                                                         #\Return #\Newline #\Return #\Newline
                                                         #\Return #\Newline))
                                   (write-text s +ragged-body+)
                                   (sleep 0.05)
                                   ;; :abort: no SSL_shutdown, so no close_notify
                                   (close s :abort t)))
                             (ignore-errors (usocket:socket-close c))))
                         :name "ragged-tls conn")
                        threads))))
            :name "ragged-tls accept")))
    (unwind-protect (funcall fn port)
      (ignore-errors (usocket:socket-close listener))
      (when (bt:thread-alive-p acceptor) (ignore-errors (bt:destroy-thread acceptor)))
      (dolist (th threads) (ignore-errors (bt:join-thread th))))))

;;; Recording proxy --------------------------------------------------------------------

(defun call-with-recording-proxy (fn)
  "An HTTP proxy on 127.0.0.1 that answers every request itself with 200 and
records its request line and Host header. Calls FN with the port and a
function that returns the records, oldest first: ((request-line host) …)."
  (let* ((listener (usocket:socket-listen "127.0.0.1" 0 :reuseaddress t
                                                        :element-type '(unsigned-byte 8)))
         (port (usocket:get-local-port listener))
         (lock (bt:make-lock "proxy"))
         (seen '())
         (acceptor
           (bt:make-thread
            (lambda ()
              (loop
                (let ((c (handler-case (usocket:socket-accept
                                        listener :element-type '(unsigned-byte 8))
                           (error () (return)))))
                  (ignore-errors
                   (let* ((s (usocket:socket-stream c))
                          (head (read-head s))
                          (host (loop for h in (rest head)
                                      for colon = (position #\: h)
                                      when (and colon (string-equal "host" (subseq h 0 colon)))
                                        return (string-trim " " (subseq h (1+ colon))))))
                     (bt:with-lock-held (lock) (push (list (first head) host) seen))
                     (write-text s (format nil "HTTP/1.1 200 OK~c~cContent-Length: 2~c~cConnection: close~c~c~c~cok"
                                           #\Return #\Newline #\Return #\Newline
                                           #\Return #\Newline #\Return #\Newline))))
                  (ignore-errors (usocket:socket-close c)))))
            :name "recording proxy")))
    (unwind-protect
         (funcall fn port (lambda () (bt:with-lock-held (lock) (reverse seen))))
      (ignore-errors (usocket:socket-close listener))
      (when (bt:thread-alive-p acceptor) (ignore-errors (bt:destroy-thread acceptor))))))
