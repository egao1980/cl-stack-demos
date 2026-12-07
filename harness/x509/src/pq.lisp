(in-package #:harness-demos-x509)

;;; Sections 11 and 12: the 2026-12 algorithm defaults, post-quantum KEMs and
;;; signatures (crypto-protocol 0.4.0 on crypto-backend-openssl 0.2.0), and
;;; which TLS key-share group a loopback handshake gets (cl-stack-ssl 3.5.9.9).

(defparameter *pq-message* (utf8 "post-quantum demo message"))

(defun timed (fn)
  "→ (values result milliseconds)."
  (let ((start (now)))
    (let ((r (funcall fn)))
      (values r (round (* 1000 (- (now) start)))))))

(defun restart-names (c)
  (mapcar (lambda (r) (string-downcase (princ-to-string (restart-name r))))
          (remove nil (compute-restarts c) :key #'restart-name)))

(defun demo-11-defaults ()
  (section "Defaults for new keys (crypto-protocol 0.4.0)")
  (note "*default-ec-curve* ~s, *default-rsa-bits* ~d, *minimum-rsa-bits* ~d"
        cp:*default-ec-curve* cp:*default-rsa-bits* cp:*minimum-rsa-bits*)
  (note "*default-kem-algorithm* ~s, *default-pq-signature-algorithm* ~s"
        cp:*default-kem-algorithm* cp:*default-pq-signature-algorithm*)
  (let* ((ec (cp:generate-key-pair :ec))
         (rsa (multiple-value-bind (k ms) (timed (lambda () (cp:generate-key-pair :rsa)))
                (note "generate-key-pair :rsa → ~a (~d ms)" k ms)
                k))
         (cert (cp:make-self-signed-certificate ec :subject '(("CN" . "p384.example")))))
    (note "generate-key-pair :ec → ~a" ec)
    (note "signature-algorithm-for-key: EC ~s, RSA ~s"
          (cp:signature-algorithm-for-key ec) (cp:signature-algorithm-for-key rsa))
    (note "make-self-signed-certificate (no :hash) → ~s"
          (cp:certificate-signature-algorithm cert))
    (check "new EC keys are P-384, RSA keys 3072 bits, the cert hash follows the key"
           (and (eq :p-384 (cp:key-curve ec)) (= 3072 (cp:key-size rsa))
                (eq :ecdsa-with-sha384 (cp:certificate-signature-algorithm cert)))))
  (section "RSA under 2048 bits: crypto-weak-key and its restarts")
  (let ((c (outcome (cp:generate-key-pair :rsa :bits 1024))))
    (note "unhandled → ~a" (show c))
    (check "1024-bit RSA signals crypto-weak-key (a crypto-key-error)"
           (and (typep c 'cp:crypto-weak-key) (typep c 'cp:crypto-key-error))))
  (let ((k (handler-bind ((cp:crypto-weak-key
                            (lambda (c)
                              (note "handler sees bits ~d, minimum ~d, restarts ~{~a~^ ~}"
                                    (cp:crypto-weak-key-bits c) (cp:crypto-weak-key-minimum c)
                                    (restart-names c))
                              (note "handler: (continue c), the caller insists")
                              (continue c))))
             (cp:generate-key-pair :rsa :bits 1024))))
    (check "CONTINUE makes the 1024-bit key anyway" (= 1024 (cp:key-size k))))
  (let ((k (handler-bind ((cp:crypto-weak-key
                            (lambda (c)
                              (note "handler: (use-value 2048 c)")
                              (use-value 2048 c))))
             (cp:generate-key-pair :rsa :bits 1024))))
    (check "USE-VALUE 2048 makes a 2048-bit key" (= 2048 (cp:key-size k)))))

(defun demo-11-kem ()
  (section "KEM: generate-kem-key-pair, kem-encapsulate, kem-decapsulate")
  (dolist (alg cp:+kem-algorithms+)
    (multiple-value-bind (pair ms) (timed (lambda () (multiple-value-list (cp:generate-kem-key-pair alg))))
      (destructuring-bind (sk pk) pair
        (multiple-value-bind (secret ct) (cp:kem-encapsulate pk)
          (let* ((back (cp:kem-decapsulate sk ct))
                 (bad (let ((b (copy-seq ct))) (setf (aref b 5) (logxor 1 (aref b 5))) b))
                 (other (cp:kem-decapsulate sk bad)))
            (note "~20s pub ~4d ~4a ct ~4d secret ~2d ~a (~d ms keygen)"
                  alg (length (cp:key-der pk)) (cp:key-encoding pk) (length ct)
                  (length secret) (short-hex secret) ms)
            (check (format nil "~(~a~): same secret both sides; a flipped ciphertext bit gives another one" alg)
                   (and (equalp secret back) (not (equalp secret other)))))))))
  (multiple-value-bind (sk pk) (cp:generate-kem-key-pair :x25519-ml-kem-768)
    (declare (ignore pk))
    (let ((r (outcome (cp:encode-private-key sk))))
      (note "encode-private-key on the hybrid key → ~a" (show r))
      (check "the hybrid has no key file format yet: crypto-unsupported"
             (typep r 'cp:crypto-unsupported))))
  (let ((r (outcome (cp:generate-kem-key-pair :rsa))))
    (note "generate-kem-key-pair :rsa → ~a" (show r))
    (check "a non-KEM name is crypto-unsupported" (typep r 'cp:crypto-unsupported))))

(defparameter *pq-signature-algorithms*
  '(:ml-dsa-44 :ml-dsa-65 :ml-dsa-87 :slh-dsa-sha2-128s :slh-dsa-sha2-128f
    :slh-dsa-shake-192f :slh-dsa-sha2-256f :ed25519))

(defun demo-11-signatures ()
  (section "PQ signatures: generate-key-pair, sign / verify (algorithm from the key)")
  (dolist (alg *pq-signature-algorithms*)
    (multiple-value-bind (sk keygen-ms) (timed (lambda () (cp:generate-key-pair alg)))
      (multiple-value-bind (sig sign-ms) (timed (lambda () (cp:sign *pq-message* :key sk)))
        (let ((pk (cp:private-key-public-key sk))
              (tampered (copy-seq *pq-message*)))
          (setf (aref tampered 0) (logxor 1 (aref tampered 0)))
          (note "~20s pub ~4d sig ~5d  keygen ~4d ms  sign ~4d ms"
                alg (length (cp:key-der pk)) (length sig) keygen-ms sign-ms)
          (check (format nil "~(~a~): verifies; a changed message is crypto-authentication-error" alg)
                 (and (cp:verify *pq-message* sig :key pk)
                      (typep (outcome (cp:verify tampered sig :key pk))
                             'cp:crypto-authentication-error)))))))
  (let ((r (outcome (cp:sign *pq-message* :key (cp:generate-key-pair :ml-dsa-65)
                                          :algorithm :ml-dsa-87))))
    (note "sign an ML-DSA-65 key as :ml-dsa-87 → ~a" (show r))
    (check "key and algorithm must agree: crypto-key-error" (typep r 'cp:crypto-key-error))))

(defvar *pq-cert* nil "ML-DSA-65 self-signed certificate (section 11).")
(defvar *pq-cert-key* nil)
(defvar *kem-1024-key* nil "ML-KEM-1024 private key; PyCA encapsulates to its public half.")

(defun demo-11-certificates ()
  (section "ML-DSA keys and certificates")
  (let* ((key (cp:generate-key-pair :ml-dsa-65))
         (pem (cp:encode-private-key key))
         (cert (cp:make-self-signed-certificate
                key :subject '(("O" . "cl-stack demo") ("CN" . "localhost"))
                    :subject-alt-names '((:dns "localhost") (:ip "127.0.0.1"))
                    :key-usage '(:digital-signature :key-cert-sign)
                    :extended-key-usage '(:server-auth) :days 7)))
    (setf *pq-cert* cert *pq-cert-key* key)
    (note "PKCS#8 PEM ~d chars, DER ~d octets (seed-only form)" (length pem) (length (cp:key-der key)))
    (check "ML-DSA-65 PKCS#8 round trip (plain and encrypted)"
           (and (equalp (cp:key-der key) (cp:key-der (cp:load-private-key pem)))
                (equalp (cp:key-der key)
                        (cp:key-der (cp:load-private-key (cp:encode-private-key key :password *password*)
                                                         :password *password*)))))
    (note "certificate ~a, signature ~s (~a)" (cp:certificate-subject-string cert)
          (cp:certificate-signature-algorithm cert) (cp:certificate-signature-algorithm-oid cert))
    (note "public key ~a, DER ~d octets" (cp:certificate-public-key cert)
          (length (cp:certificate-der cert)))
    (check "the ML-DSA certificate verifies against itself"
           (cp:verify-certificate-signature cert cert))
    (save "pq-cert.pem" (cp:encode-certificate cert))
    (save "pq-key.pem" pem)
    (save "pq-msg.bin" *pq-message*)
    (save "pq-msg.sig" (cp:sign *pq-message* :key key))
    (multiple-value-bind (ksk kpk) (cp:generate-kem-key-pair :ml-kem-768)
      (multiple-value-bind (secret ct) (cp:kem-encapsulate kpk)
        (save "lisp-mlkem768-key.pem" (cp:encode-private-key ksk))
        (save "lisp-mlkem768.ct" ct)
        (save "lisp-mlkem768.secret" secret)))
    (multiple-value-bind (ksk kpk) (cp:generate-kem-key-pair :ml-kem-1024)
      (setf *kem-1024-key* ksk)
      (save "lisp-mlkem1024-pub.pem" (cp:encode-public-key kpk)))))

(defun demo-11-crosscheck ()
  (section "Cross-check: PyCA cryptography and the openssl CLI")
  (multiple-value-bind (code out err)
      (run-command (list "uv" "run" "--no-project" "--with" "cryptography" "python"
                         (script "pq_check.py") (namestring *tmp*)))
    (let ((lines (output-lines out)))
      (dolist (line lines) (note "| ~a" (hide-tmp line)))
      (unless (eql 0 code)
        (note "python exit ~a~{~%  ! ~a~}" code (last (output-lines err) 3)))
      (dolist (want '("lisp ml-kem-768 ciphertext: same secret True"
                      "lisp ml-dsa-65 signature: verifies True"
                      "lisp ml-dsa-65 certificate: signature verifies True"))
        (check (format nil "PyCA: ~a" want) (find want lines :test #'string=)))
      (let ((py-secret (find-if (lambda (l) (eql 0 (search "py ml-kem-1024 secret " l))) lines)))
        (when py-secret
          (let ((mine (cp:kem-decapsulate *kem-1024-key*
                                          (file-octets (tmp-file "py-mlkem1024.ct")))))
            (note "Lisp decapsulates the PyCA ML-KEM-1024 ciphertext → ~a" (hex mine))
            (check "Lisp gets the secret PyCA encapsulated"
                   (string= (hex mine) (subseq py-secret (length "py ml-kem-1024 secret ")))))))
      (let ((r (outcome (cp:verify (file-octets (tmp-file "pq-msg.bin"))
                                   (file-octets (tmp-file "py-mldsa87.sig"))
                                   :key (cp:load-public-key (pathname (tmp-file "py-mldsa87-pub.pem")))))))
        (note "Lisp verifies the PyCA ML-DSA-87 signature → ~a" (show r))
        (check "PyCA ML-DSA-87 signature verifies in Lisp" (eq t r)))))
  (multiple-value-bind (code out) (run-command (list "openssl" "version"))
    (declare (ignore code))
    (note "$ openssl version → ~a" (first (output-lines out))))
  (multiple-value-bind (code out err)
      (run-command (list "openssl" "verify" "-CAfile" (tmp-file "pq-cert.pem") (tmp-file "pq-cert.pem")))
    (note "$ openssl verify -CAfile pq-cert.pem pq-cert.pem → ~a~@[ ~a~]"
          (hide-tmp (first (output-lines out))) (first (output-lines err)))
    (check "openssl CLI verifies the Lisp ML-DSA certificate" (eql 0 code)))
  (multiple-value-bind (code out)
      (run-command (list "openssl" "x509" "-in" (tmp-file "pq-cert.pem") "-noout" "-text"))
    (declare (ignore code))
    (dolist (line (output-lines out))
      (when (or (search "Signature Algorithm" line) (search "Public Key Algorithm" line)
                (search "Subject:" line) (search "DNS:" line))
        (note "| ~a" (string-trim " " line)))))
  (multiple-value-bind (code out err)
      (run-command (list "openssl" "pkeyutl" "-verify" "-rawin" "-inkey" (tmp-file "pq-key.pem")
                         "-in" (tmp-file "pq-msg.bin") "-sigfile" (tmp-file "pq-msg.sig")))
    (note "$ openssl pkeyutl -verify (Lisp key, Lisp signature) → ~a~@[ ~a~]"
          (first (output-lines out)) (first (output-lines err)))
    (check "openssl CLI verifies the Lisp ML-DSA signature" (eql 0 code))))

(defun demo-11-ironclad ()
  (section "The Ironclad backend has no post-quantum algorithms")
  (let ((ib (ironclad-backend)))
    (dolist (c `(("generate-key-pair :ml-dsa-65" ,(lambda () (cp:generate-key-pair :ml-dsa-65 :backend ib)))
                 ("generate-kem-key-pair :ml-kem-768" ,(lambda () (cp:generate-kem-key-pair :ml-kem-768 :backend ib)))
                 ("sign :slh-dsa-sha2-128s" ,(lambda () (cp:sign *pq-message* :algorithm :slh-dsa-sha2-128s
                                                                 :key (cp:generate-key-pair :ed25519 :backend ib)
                                                                 :backend ib)))))
      (destructuring-bind (label fn) c
        (let ((r (outcome (funcall fn))))
          (note "~36a → ~a" label (show r))
          (check (format nil "ironclad ~a: crypto-unsupported" label)
                 (typep r 'cp:crypto-unsupported)))))
    (let ((ec (cp:generate-key-pair :ec :backend ib)))
      (note "ironclad generate-key-pair :ec → ~a" (type-of ec))
      (check "ironclad :ec is P-384 too" (eq :p-384 (getf (cp:key-components ec) :curve))))))

(defun demo-11 ()
  (banner "11. Algorithm defaults (2026-12) and post-quantum crypto")
  (demo-11-defaults)
  (demo-11-kem)
  (demo-11-signatures)
  (demo-11-certificates)
  (demo-11-crosscheck)
  (demo-11-ironclad))

;;; Section 12: TLS key-share groups.

(defun connection-info (cl+ssl-stream)
  (let ((ssl (cl-stack-ssl:ssl-stream-handle cl+ssl-stream)))
    (list (cl-stack-ssl:ssl-version-name ssl) (cl-stack-ssl:ssl-cipher-name ssl)
          (cl-stack-ssl:ssl-group-name ssl))))

(defun serve-info (listener certificate key)
  "Accept one TLS connection, note what was negotiated, answer one line.
→ (:served version cipher group) or (:refused condition)."
  (handler-case
      (let ((s (ios:tls-accept listener :certificate certificate :key key
                                        :timeout 30 :handshake-timeout 10
                                        :read-timeout 10 :write-timeout 10)))
        (unwind-protect
             (let ((info (connection-info (ios:tls-stream-ssl-stream s))))
               (read-line-octets s)
               (write-line-octets "hello back" s)
               (cons :served info))
          (close s)))
    (error (e) (list :refused e))))

(defun lisp-info-client (port ca-file)
  (let ((raw (ios:socket-connect "127.0.0.1" port :connect-timeout 5 :read-timeout 5
                                                  :write-timeout 5))
        (tls nil))
    (unwind-protect
         (progn
           (setf tls (cl+ssl:with-global-context
                         ((let ((ctx (cl+ssl:make-context :verify-location ca-file
                                                          :verify-mode cl+ssl:+ssl-verify-peer+)))
                            (cl-stack-ssl:apply-tls-defaults :context ctx))
                          :auto-free-p t)
                       (ios:wrap-tls (ios:with-io-deadline (5)
                                       (cl+ssl:make-ssl-client-stream
                                        (ios:deadline-stream-fd raw)
                                        :hostname "localhost" :verify :required))
                                     raw)))
           (let ((info (connection-info (ios:tls-stream-ssl-stream tls))))
             (write-line-octets "hello" tls)
             (read-line-octets tls)
             info))
      (if tls (close tls) (close raw :abort t)))))

(defun python-group (port cafile &rest options)
  (spawn "python tls group"
         (lambda ()
           (multiple-value-list
            (run-command (list* "uv" "run" "--no-project" "--python" "3.15" "python"
                                (script "tls_group_client.py") (princ-to-string port) cafile
                                options)
                         :timeout 180)))))

(defun demo-12 ()
  (banner "12. TLS key-share groups on loopback (cl-stack-ssl 3.5.9.9 defaults)")
  (let ((g (cl-stack-ssl:ssl-ctx-cipher-names :global)))
    (note "global SSL_CTX: minimum version #x~x (TLS 1.2), ~d suites:"
          (cl-stack-ssl:ssl-ctx-min-proto-version :global) (length g))
    (note "  ~{~a~^ ~}" g)
    (check "global SSL_CTX: TLS 1.2 floor; TLS 1.2 suites are ECDHE + AEAD only"
           (and (= cl-stack-ssl:+tls1-2-version+ (cl-stack-ssl:ssl-ctx-min-proto-version :global))
                (every (lambda (n) (or (eql 0 (search "TLS_" n))
                                       (and (eql 0 (search "ECDHE-" n))
                                            (or (search "GCM" n) (search "CHACHA20" n)))))
                       g))))
  (ios:with-listener (l "127.0.0.1" 0)
    (let ((port (ios:socket-listener-port l)))
      (note "listening on 127.0.0.1:<port>")
      (dolist (server `(("EC P-256 leaf from section 2" ,(tmp-file "leaf.pem") ,(tmp-file "leaf-key.pem")
                                                        ,(tmp-file "ca.pem"))
                        ("ML-DSA-65 certificate from section 11" ,(tmp-file "pq-cert.pem")
                                                                 ,(tmp-file "pq-key.pem")
                                                                 ,(tmp-file "pq-cert.pem"))))
        (destructuring-bind (label cert key ca) server
          (section (format nil "Lisp client ↔ Lisp server, server certificate: ~a" label))
          (let* ((client (spawn "lisp tls info client" (lambda () (lisp-info-client port ca))))
                 (served (serve-info l cert key))
                 (r (join-within client 15)))
            (note "server: ~a" (if (eq :served (first served))
                                   (format nil "~{~a~^ ~}" (rest served))
                                   (ssl-reason (second served))))
            (note "client: ~a" (if (consp r) (format nil "~{~a~^ ~}" r) (ssl-reason r)))
            (check (format nil "TLS 1.3 with X25519MLKEM768 (~a)" label)
                   (and (consp r) (equal "TLSv1.3" (first r))
                        (equal "X25519MLKEM768" (third r)))))))
      (dolist (case `(("Python 3.15 ssl, default groups" () "X25519MLKEM768" "TLSv1.3")
                      ("Python, groups X25519 only" ("--groups" "X25519") "x25519" "TLSv1.3")
                      ("Python, TLS 1.2 only" ("--max12") "x25519" "TLSv1.2")
                      ("Python, TLS 1.2 + legacy AES256-SHA only" ("--max12" "--ciphers" "AES256-SHA")
                       nil nil)))
        (destructuring-bind (label options group version) case
          (section label)
          (let* ((py (apply #'python-group port (tmp-file "ca.pem") options))
                 (served (serve-info l (tmp-file "leaf.pem") (tmp-file "leaf-key.pem")))
                 (lines (show-python (join-within py 180))))
            (note "server: ~a" (if (eq :served (first served))
                                   (format nil "~{~a~^ ~}" (rest served))
                                   (ssl-reason (second served))))
            (if group
                (check (format nil "~a → ~a, group ~a" label version group)
                       (and (eq :served (first served))
                            (equal version (second served))
                            (string-equal group (fourth served))
                            (find-if (lambda (l) (search (format nil "group ~a" group) l :test #'char-equal)) lines)))
                (check "a client with only legacy suites is refused"
                       (eq :refused (first served))))))))))
