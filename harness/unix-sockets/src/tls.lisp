(in-package #:harness-demos-unix-sockets)

;;; Demo 6: TLS-ACCEPT over a Unix-domain listener, TLS-STREAM-INFO
;;; (io-protocol#31).

(defvar *cert* nil)
(defvar *key* nil)

(defun make-self-signed ()
  "An EC P-256 certificate for localhost, valid 1 day. Sets *CERT* and *KEY*."
  (setf *cert* (tmp-file "server.crt") *key* (tmp-file "server.key"))
  (openssl "req" "-x509" "-newkey" "ec" "-pkeyopt" "ec_paramgen_curve:prime256v1"
           "-nodes" "-keyout" *key* "-out" *cert* "-days" "1" "-subj" "/CN=localhost"
           "-addext" "subjectAltName=DNS:localhost"))

(defun tls-unix-client (path)
  "unix-connect to PATH, then TLS that verifies *CERT* for the name localhost.
→ a TLS-STREAM."
  (let ((raw (ios:unix-connect path :connect-timeout 5 :read-timeout 5 :write-timeout 5))
        (ok nil))
    (unwind-protect
         (prog1 (cl+ssl:with-global-context ((cl+ssl:make-context :verify-location *cert*
                                                                  :verify-mode cl+ssl:+ssl-verify-peer+)
                                             :auto-free-p t)
                  (ios:wrap-tls (ios:with-io-deadline (5)
                                  (cl+ssl:make-ssl-client-stream (ios:deadline-stream-fd raw)
                                                                 :hostname "localhost"
                                                                 :verify :required))
                                raw))
           (setf ok t))
      (unless ok (close raw :abort t)))))

(defun info-string (info)
  (if info
      (format nil "~a ~a ~a" (getf info :version) (getf info :cipher) (getf info :group))
      "NIL"))

(defun demo-6 ()
  (banner "Demo 6: tls-accept over a Unix socket; tls-stream-info")
  (make-self-signed)
  (note "openssl ~a" (openssl "version"))
  (note "made ~a (~a) and ~a" *cert* (openssl "x509" "-in" *cert* "-noout" "-subject") *key*)
  (let ((path (tmp-file "tls.sock")))
    (ios:with-unix-listener (l path :mode #o600)
      (section "a Lisp client: unix-connect, cl+ssl verifying the certificate for localhost, wrap-tls")
      (let* ((client (spawn "tls client"
                            (lambda ()
                              (let ((tls (tls-unix-client path)))
                                (let ((info (ios:tls-stream-info tls))
                                      (reply (progn (write-line-octets "hello over TLS over AF_UNIX" tls)
                                                    (read-line-octets tls))))
                                  (close tls)
                                  (list info reply (ios:tls-stream-info tls)))))))
             (s (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 5
                                  :read-timeout 5 :write-timeout 5)))
        (note "tls-accept on the Unix listener → ~a" (type-of s))
        (let ((info (ios:tls-stream-info s)))
          (note "server (tls-stream-info s) → ~s" info)
          (note "peer credentials through (tls-stream-raw s) → ~a"
                (creds-string (ios:socket-peer-credentials (ios:tls-stream-raw s))))
          (multiple-value-bind (lines err) (echo-session s)
            (note "server read ~s, then ~:[end of file~;~:*~a~]" lines (and err (describe-condition err))))
          (close s)
          (note "server (tls-stream-info s) after close → ~s" (ios:tls-stream-info s))
          (let ((r (join-within client 10)))
            (if (typep r 'condition)
                (note "client → ~a" (describe-condition r))
                (destructuring-bind (cinfo reply after) r
                  (note "client (tls-stream-info tls) → ~a" (info-string cinfo))
                  (note "client got ~s; tls-stream-info after its close → ~s" reply after)
                  (check "TLS echo over AF_UNIX with a verified certificate"
                         (equal reply (echo-reply "hello over TLS over AF_UNIX")))
                  (check "both sides: TLSv1.3, the same cipher and group"
                         (and (equal (getf info :version) "TLSv1.3") (equal info cinfo)))
                  (check "the key share is the hybrid post-quantum X25519MLKEM768"
                         (equal (getf info :group) "X25519MLKEM768"))
                  (check "tls-stream-info → NIL once closed, on both sides"
                         (and (null after) (null (ios:tls-stream-info s)))))))))

      (section "a client that does not speak TLS: tls-accept signals, the listener stays open")
      (let* ((client (spawn "plain client"
                            (lambda ()
                              (let ((c (ios:unix-connect path :connect-timeout 5 :read-timeout 5)))
                                (unwind-protect
                                     (progn (write-line-octets "GET / HTTP/1.0" c)
                                            (read-byte c nil :eof))
                                  (close c :abort t))))))
             (r (timed (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 5))))
        (join-within client 5)
        (note "tls-accept → ~s" (type-of r))
        (when (typep r 'ios:io-socket-error)
          (let ((cause (ios:io-socket-error-cause r)))
            (note "    io-socket-error-cause: ~s" (type-of cause))))
        (check "TLS-HANDSHAKE-ERROR (an IO-SOCKET-ERROR)" (typep r 'ios:tls-handshake-error))
        (check "the listener is still open" (ios:open-listener-p l))
        (let* ((client (spawn "tls client 2"
                              (lambda ()
                                (let ((tls (tls-unix-client path)))
                                  (unwind-protect
                                       (progn (write-line-octets "again" tls) (read-line-octets tls))
                                    (close tls))))))
               (s (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 5
                                    :read-timeout 5 :write-timeout 5)))
          (unwind-protect (echo-session s) (close s))
          (check "a good client after that is served" (equal (join-within client 10) (echo-reply "again"))))))))
