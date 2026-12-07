(in-package #:harness-demos-x509)

;;; Section 8: the Lisp-made leaf certificate and its encrypted PKCS#8 key on
;;; a loopback io-socket TLS listener; Lisp (cl+ssl) and Python (ssl) clients
;;; that trust only the Lisp-made CA.

(defun script (name)
  (namestring (asdf:system-relative-pathname "harness-demos-x509"
                                             (format nil "python/~a" name))))

(defun ssl-reason (thing)
  "A condition's type and its OpenSSL reason, without handle addresses."
  (if (not (typep thing 'condition))
      (princ-to-string thing)
      (let* ((msg (substitute #\Space #\Newline (princ-to-string thing)))
             (cause (and (typep thing 'ios:tls-handshake-error)
                         (ignore-errors (slot-value thing 'ios::cause))))
             (msg (if cause
                      (substitute #\Space #\Newline (princ-to-string cause))
                      msg))
             (at (search "SSL routines:" msg))
             (reason (if at
                         (let* ((tail (subseq msg (+ at (length "SSL routines:"))))
                                (colon (position #\: tail))
                                (rest (if colon (subseq tail (1+ colon)) tail))
                                (end (position #\: rest)))
                           (subseq rest 0 end))
                         (subseq msg 0 (min 120 (length msg)))))
             (verify (search "X509_V_ERR" msg)))
        (format nil "~s: ~a~@[ (~a)~]" (type-of thing) reason
                (and verify (subseq msg verify (position-if (lambda (ch) (member ch '(#\Space #\,)))
                                                            msg :start verify)))))))

(defun tls-client (port ca-file hostname)
  "Connect, verify the server against CA-FILE and HOSTNAME, send one line.
→ (list peer-common-names peer-sha256-hex reply)."
  (let ((raw (ios:socket-connect "127.0.0.1" port :connect-timeout 5 :read-timeout 5
                                                  :write-timeout 5))
        (tls nil))
    (unwind-protect
         (progn
           (setf tls (cl+ssl:with-global-context
                         ((cl+ssl:make-context :verify-location ca-file
                                               :verify-mode cl+ssl:+ssl-verify-peer+)
                          :auto-free-p t)
                       (ios:wrap-tls (ios:with-io-deadline (5)
                                       (cl+ssl:make-ssl-client-stream
                                        (ios:deadline-stream-fd raw)
                                        :hostname hostname :verify :required))
                                     raw)))
           (let ((x509 (cl+ssl:ssl-stream-x509-certificate (ios:tls-stream-ssl-stream tls))))
             (write-line-octets (format nil "hello from a Lisp client (~a)" hostname) tls)
             (list (cl+ssl:certificate-subject-common-names x509)
                   (hex (cl+ssl:certificate-fingerprint x509 :sha256))
                   (read-line-octets tls))))
      (if tls (close tls) (close raw :abort t)))))

(defun serve-one (listener)
  "Accept one TLS connection with the Lisp-made leaf and encrypted key, answer
one line. → (:served line) or (:refused condition)."
  (handler-case
      (let ((s (ios:tls-accept listener
                               :certificate (tmp-file "leaf.pem")
                               :key (tmp-file "leaf-key-enc.pem")
                               :password *password*
                               :timeout 30 :handshake-timeout 10
                               :read-timeout 10 :write-timeout 10)))
        (unwind-protect
             (let ((line (read-line-octets s)))
               (write-line-octets (format nil "hello back from the Lisp server, leaf ~a"
                                          (cp:certificate-subject-string *leaf*))
                                  s)
               (list :served line))
          (close s)))
    (error (e) (list :refused e))))

(defun python-tls (port server-hostname cafile)
  (spawn "python tls"
         (lambda ()
           (multiple-value-list
            (run-command (list "uv" "run" "--no-project" "python" (script "tls_client.py")
                               (princ-to-string port) server-hostname cafile)
                         :timeout 120)))))

(defun show-python (result)
  "Print the Python side's stdout (and stderr on failure). → the stdout lines."
  (if (consp result)
      (destructuring-bind (code out err) result
        (let ((lines (output-lines out)))
          (dolist (line lines) (note "| ~a" (hide-tmp line)))
          (unless (eql 0 code)
            (note "python exit ~a~{~%  ! ~a~}" code (last (output-lines err) 3)))
          lines))
      (progn (note "python: ~a" (show result)) nil)))

(defun demo-8 ()
  (banner "8. The leaf on a loopback TLS listener (io-socket tls-accept)")
  (note "server: certificate <tmp>/leaf.pem, key <tmp>/leaf-key-enc.pem (encrypted PKCS#8, :password)")
  (note "clients trust only <tmp>/ca.pem, the Lisp-made CA")
  (let ((leaf-sha (hex (cp:certificate-fingerprint *leaf*))))
    (ios:with-listener (l "127.0.0.1" 0)
      (let ((port (ios:socket-listener-port l)))
        (note "listening on 127.0.0.1:<port>")

        (section "Lisp client (cl+ssl), CA = ca.pem, host name localhost")
        (let* ((client (spawn "lisp tls client"
                              (let ((ca (tmp-file "ca.pem"))) (lambda () (tls-client port ca "localhost")))))
               (served (serve-one l))
               (r (join-within client 15)))
          (note "server: ~a" (if (eq :served (first served))
                                 (format nil "read ~s" (second served))
                                 (ssl-reason (second served))))
          (if (consp r)
              (destructuring-bind (cns sha reply) r
                (note "client: verified; peer CN ~s" cns)
                (note "client: peer sha256 ~a" sha)
                (note "client: reply ~s" reply)
                (check "the client verified the chain and the name; the served certificate is the Lisp-made leaf"
                       (and (equal sha leaf-sha) (search "hello back" reply))))
              (progn (note "client: ~a" (ssl-reason r))
                     (check "Lisp client round trip" nil))))

        (section "Lisp client, host name wrong.test (not in the SANs)")
        (let* ((client (spawn "lisp tls client 2"
                              (let ((ca (tmp-file "ca.pem"))) (lambda () (tls-client port ca "wrong.test")))))
               (served (serve-one l))
               (r (join-within client 15)))
          (note "client: ~a" (if (consp r) r (ssl-reason r)))
          (note "server: ~a" (if (eq :served (first served))
                                 (format nil "read ~s" (second served))
                                 (ssl-reason (second served))))
          (check "a name not in the SANs is refused by the client" (typep r 'condition)))

        (section "Lisp client that trusts another certificate (the Ed25519 one), not the CA")
        (let ((other (save "other-ca.pem" (cp:encode-certificate *ed-cert*))))
          (let* ((client (spawn "lisp tls client 3"
                                (lambda () (tls-client port other "localhost"))))
                 (served (serve-one l))
                 (r (join-within client 15)))
            (note "client: ~a" (if (consp r) r (ssl-reason r)))
            (note "server: ~a" (if (eq :served (first served))
                                   (format nil "read ~s" (second served))
                                   (ssl-reason (second served))))
            (check "an untrusted issuer is refused by the client" (typep r 'condition))))

        (dolist (case `(("127.0.0.1" ,(tmp-file "ca.pem") t)
                        ("localhost" ,(tmp-file "ca.pem") t)
                        ("x509-demo.test" ,(tmp-file "ca.pem") t)
                        ("127.0.0.1" "-" nil)))
          (destructuring-bind (name cafile expect-ok) case
            (section (format nil "Python ssl client, server_hostname ~a, ~a"
                             name (if (string= cafile "-") "system trust store" "cafile = ca.pem")))
            (let* ((py (python-tls port name cafile))
                   (served (serve-one l))
                   (lines (show-python (join-within py 120))))
              (note "server: ~a" (if (eq :served (first served))
                                     (format nil "read ~s" (second served))
                                     (ssl-reason (second served))))
              (if expect-ok
                  (check (format nil "Python verified ~a and saw the same leaf (sha256)" name)
                         (and (eq :served (first served))
                              (find (format nil "peer sha256 ~a" leaf-sha) lines :test #'string=)))
                  (check "without the CA, Python refuses the certificate"
                         (and (eq :refused (first served))
                              (find-if (lambda (l) (search "CERTIFICATE_VERIFY_FAILED" l)) lines)))))))))))
