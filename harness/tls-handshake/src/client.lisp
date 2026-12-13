(in-package #:harness-demos-tls-handshake)

;;;; A client SSL* made with cl-stack-ssl's handshake surface, on two memory
;;;; BIOs. OpenSSL never sees the socket: the demo carries the ciphertext
;;;; between the BIOs and an io-socket connection, one TLS record at a time,
;;;; as a proxy tunnel or an event loop would.

(defstruct link socket ssl rbio wbio
  (buf (make-array 18437 :element-type '(unsigned-byte 8)))
  (out 0) (in 0))

(defun open-link (port &key hostname alpn (context (ssl:current-global-context)))
  "Connect to 127.0.0.1:PORT and set up (not run) a client SSL* on CONTEXT."
  (let* ((socket (ios:socket-connect "127.0.0.1" port :connect-timeout 5 :read-timeout 10))
         (ssl (ssl:ssl-new context))
         (rbio (ssl:make-memory-bio))
         (wbio (ssl:make-memory-bio)))
    (ssl:ssl-set-bio ssl rbio wbio)
    (when hostname (ssl:ssl-set-hostname ssl hostname))
    (when alpn (ssl:ssl-set-alpn-protocols ssl alpn))
    (ssl:ssl-set-connect-state ssl)
    (make-link :socket socket :ssl ssl :rbio rbio :wbio wbio)))

(defun flush (link)
  "Send what OpenSSL wrote into the write BIO."
  (let ((buf (link-buf link)))
    (loop for n = (ssl:bio-read (link-wbio link) buf)
          while (plusp n)
          do (write-sequence buf (link-socket link) :end n)
             (incf (link-out link) n))
    (finish-output (link-socket link))))

(defun fill-record (link)
  "Read one TLS record (5-octet header, then its body) into the read BIO.
A header that is no TLS record type (20-24) goes to OpenSSL alone: it
refuses it, and the body is not waited for."
  (let* ((buf (link-buf link))
         (socket (link-socket link))
         (n (read-sequence buf socket :end 5)))
    (when (zerop n)
      (error 'end-of-file :stream socket))
    (when (and (= n 5) (<= 20 (aref buf 0) 24))
      (let ((len (min (+ (ash (aref buf 3) 8) (aref buf 4)) (- (length buf) 5))))
        (setf n (read-sequence buf socket :start 5 :end (+ 5 len)))))
    (incf (link-in link) n)
    (ssl:bio-write (link-rbio link) buf :end n)))

(defun drive (link operation fn &key flush-first)
  "Call FN (an SSL_* call) until it returns a positive value, carrying
ciphertext as OpenSSL asks. Any other error: SSL-IO-ERROR, then the alert
OpenSSL wrote is flushed. BIO-READ clears the thread's error queue
(cl-stack-ssl#54), so SSL_get_error and the queue are read before the flush;
FLUSH-FIRST flushes first, as a plain driver would."
  (let ((ssl (link-ssl link)))
    (loop
      (let ((ret (funcall fn)))
        (when (or flush-first (plusp ret))
          (flush link))
        (when (plusp ret)
          (return ret))
        (let ((code (ssl:ssl-get-error ssl ret)))
          (case (ssl:ssl-error-name code)
            (:want-read (flush link) (fill-record link))
            (:want-write (flush link))
            (t (unwind-protect
                    (ssl:signal-ssl-io-error ssl ret :operation operation :code code)
                 (flush link)))))))))

(defun handshake (link &key flush-first)
  (drive link "SSL_connect" (lambda () (ssl:ssl-connect (link-ssl link)))
         :flush-first flush-first))

(defun ping (link)
  "Send ping, → the four octets that come back, as text."
  (let ((ssl (link-ssl link))
        (in (make-array 4 :element-type '(unsigned-byte 8))))
    (drive link "SSL_write" (lambda () (ssl:ssl-write ssl (octets "ping"))))
    (text in (drive link "SSL_read" (lambda () (ssl:ssl-read ssl in))))))

(defun close-link (link)
  (ignore-errors (ssl:ssl-shutdown (link-ssl link)) (flush link))
  (ssl:ssl-free (link-ssl link))                ; frees both BIOs too
  (ignore-errors (close (link-socket link))))

(defmacro with-link ((var port &rest keys) &body body)
  `(let ((,var (open-link ,port ,@keys)))
     (unwind-protect (progn ,@body) (close-link ,var))))

(defun verify (link hostname)
  "SSL-VERIFY-PEER with an ACCEPT-PINNED restart: a handler that knows the
certificate (its SHA-256 is pinned) accepts it in spite of the chain."
  (restart-case (ssl:ssl-verify-peer (link-ssl link) hostname)
    (accept-pinned ()
      :report "Accept the certificate: its SHA-256 fingerprint is pinned."
      :accepted-by-pin)))

(defun peer-fingerprint (link)
  (let ((der (ssl:ssl-peer-certificate (link-ssl link))))
    (and der (fingerprint der))))
