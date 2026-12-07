(in-package #:harness-demos-x509)

;;; Section 10: the same calls on crypto-backend-ironclad, the default
;;; backend. Since crypto-protocol 0.5 certificates, CSRs, PKCS#8 and
;;; PKCS#12 are parsed and built in Lisp on asn1-protocol; Ironclad only
;;; does the math, so it has them on every OS.

(defun ironclad-backend ()
  (crypto-backend-ironclad:make-ironclad-crypto-backend))

(defclass openssl+ironclad (crypto-backend-openssl:openssl-crypto-backend
                            crypto-backend-ironclad:ironclad-crypto-backend)
  ()
  (:documentation "The mix the crypto-backend-openssl README shows."))

(defun flip-name (der)
  "DER with one letter of \"x509-demo.test\" changed: still parses, signature broken."
  (let* ((copy (copy-seq der))
         (at (search (utf8 "x509-demo.test") copy)))
    (setf (aref copy at) (char-code #\y))
    copy))

(defun brief (r)
  "One line: a PEM string as its first line and length, decoded PEM as labels and sizes."
  (cond ((stringp r) (format nil "~a (~d chars)" (first (output-lines r)) (length r)))
        ((and (consp r) (consp (first r)))
         (format nil "~{~a~^, ~}" (mapcar (lambda (e) (format nil "~a, ~d octets" (car e) (length (cdr e)))) r)))
        (t (show r))))

(defun openssl-reads (args)
  "Run the openssl CLI; → its exit code, printing the first lines it wrote."
  (multiple-value-bind (code out err) (run-command (cons "openssl" args) :timeout 60)
    (dolist (line (subseq (output-lines (concatenate 'string out err)) 0
                          (min 3 (length (output-lines (concatenate 'string out err))))))
      (note "  openssl: ~a" (hide-tmp line)))
    code))

(defun demo-10 ()
  (banner "10. The default backend (crypto-backend-ironclad) with the same calls")
  (let* ((ib (ironclad-backend))
         (pem (cp:encode-certificate *leaf*))
         (k (key "ec-p256"))
         (p12 (file-octets (tmp-file "leaf.p12")))
         (calls
           `(("decode-pem" ,(lambda () (cp:decode-pem pem :backend ib)))
             ("encode-pem" ,(lambda () (cp:encode-pem "CERTIFICATE" (cp:certificate-der *leaf*) :backend ib)))
             ("load-certificate" ,(lambda () (cp:load-certificate pem :backend ib)))
             ("encode-certificate :pem" ,(lambda () (cp:encode-certificate *leaf* :backend ib)))
             ("encode-certificate :der" ,(lambda () (length (cp:encode-certificate *leaf* :encoding :der :backend ib))))
             ("certificate-fingerprint" ,(lambda () (hex (cp:certificate-fingerprint *leaf* :backend ib))))
             ("verify-certificate-signature" ,(lambda () (cp:verify-certificate-signature *leaf* *ca* :backend ib)))
             ("load-private-key" ,(lambda () (cp:load-private-key (cp:encode-private-key k) :backend ib)))
             ("load-public-key" ,(lambda () (cp:load-public-key (cp:encode-public-key k) :backend ib)))
             ("encode-private-key" ,(lambda () (cp:encode-private-key k :backend ib)))
             ("encode-public-key" ,(lambda () (cp:encode-public-key k :backend ib)))
             ("make-self-signed-certificate" ,(lambda () (cp:make-self-signed-certificate
                                                          k :subject '(("CN" . "x")) :backend ib)))
             ("load-pkcs12" ,(lambda () (cp:load-pkcs12 p12 :password *password* :backend ib)))
             ("encode-pkcs12" ,(lambda () (length (cp:encode-pkcs12 :private-key k :certificate *leaf*
                                                                    :password *password* :backend ib))))
             ("generate-key-pair :ed25519" ,(lambda () (cp:generate-key-pair :ed25519 :backend ib)))
             ("generate-key-pair :ecdsa-p256-sha256" ,(lambda () (cp:generate-key-pair :ecdsa-p256-sha256 :backend ib)))
             ("generate-key-pair :ec" ,(lambda () (cp:generate-key-pair :ec :backend ib)))
             ("generate-key-pair :rsa" ,(lambda () (cp:generate-key-pair :rsa :backend ib)))
             ("generate-key-pair :rsa-pss-sha256 :bits 3072" ,(lambda () (cp:generate-key-pair :rsa-pss-sha256 :bits 3072 :backend ib)))))
         (failed 0))
    (note "backend ~a" ib)
    (dolist (c calls)
      (destructuring-bind (label fn) c
        (let ((r (outcome (funcall fn))))
          (when (typep r 'condition) (incf failed))
          (note "~44a → ~a" label (brief r)))))
    (check (format nil "all ~d calls work (crypto-backend-ironclad 0.3.0: 12 were crypto-unsupported)"
                   (length calls))
           (zerop failed))
    (let ((r (outcome (cp:generate-key-pair :rsa :bits 3072 :backend ib))))
      (check (format nil "generate-key-pair gives crypto-protocol key objects (got ~a)" (type-of r))
             (typep r 'cp:private-key)))
    (let ((r (outcome (cp:generate-key-pair :ecdsa-p256-sha256 :curve :p-384 :backend ib))))
      (note ":ecdsa-p256-sha256 :curve :p-384 → ~a" (show r))
      (check "an option the algorithm can't take (:curve) is still crypto-unsupported"
             (typep r 'cp:crypto-unsupported)))

    (section "a small PKI made with Ironclad only")
    (let* ((ca-key (cp:generate-key-pair :ec :backend ib))
           (leaf-key (cp:generate-key-pair :ec :curve :p-256 :backend ib))
           (rsa-key (cp:generate-key-pair :rsa :bits 2048 :backend ib))
           (ca (cp:make-self-signed-certificate
                ca-key :subject '(("O" . "x509 demo") ("CN" . "ironclad root CA"))
                       :ca t :path-length 0 :key-usage '(:key-cert-sign :crl-sign)
                       :days 30 :backend ib))
           (leaf (cp:make-certificate
                  :subject '(("CN" . "ironclad.x509-demo.test"))
                  :issuer ca :public-key (cp:private-key-public-key leaf-key) :signing-key ca-key
                  :subject-alt-names '((:dns "ironclad.x509-demo.test") (:ip "127.0.0.1"))
                  :extended-key-usage '(:server-auth) :days 7 :backend ib))
           (rsa-ca (cp:make-self-signed-certificate
                    rsa-key :subject '(("CN" . "ironclad RSA")) :days 1 :backend ib)))
      (note "CA (P-384)  ~a" ca)
      (note "leaf        ~a" leaf)
      (note "RSA         ~a" rsa-ca)
      (note "signature algorithms: CA ~(~a~), leaf ~(~a~), RSA ~(~a~)"
            (cp:certificate-signature-algorithm ca) (cp:certificate-signature-algorithm leaf)
            (cp:certificate-signature-algorithm rsa-ca))
      (note "leaf SANs   ~s" (cp:certificate-subject-alt-names leaf))
      (check "Ironclad verifies its own leaf against its own CA"
             (eq t (cp:verify-certificate-signature leaf ca :backend ib)))
      (check "the OpenSSL backend verifies the Ironclad-made leaf and RSA certificate"
             (and (eq t (cp:verify-certificate-signature leaf ca))
                  (eq t (cp:verify-certificate-signature rsa-ca rsa-ca))))
      (check "Ironclad verifies the OpenSSL-made EC and RSA leaves (section 2) against the OpenSSL CA"
             (and (eq t (cp:verify-certificate-signature *leaf* *ca* :backend ib))
                  (eq t (cp:verify-certificate-signature *rsa-leaf* *ca* :backend ib))))
      (let* ((bad (cp:load-certificate (flip-name (cp:certificate-der leaf)) :format :der :backend ib))
             (r (outcome (cp:verify-certificate-signature bad ca :backend ib))))
        (note "leaf with one subject letter changed: ~a → verify ~a" bad (show r))
        (check "a changed leaf fails the Ironclad check" (not (eq t r))))
      (let ((ca-path (save "ironclad-ca.pem" (cp:encode-certificate ca)))
            (leaf-path (save "ironclad-leaf.pem" (cp:encode-certificate leaf))))
        (check "openssl verify -CAfile ironclad-ca.pem ironclad-leaf.pem: exit 0"
               (eql 0 (openssl-reads (list "verify" "-CAfile" ca-path leaf-path)))))

      (section "Ironclad key files: encrypted PKCS#8 and PKCS#12")
      (let* ((enc (cp:encode-private-key leaf-key :password *password* :backend ib))
             (path (save "ironclad-leaf-key.pem" enc)))
        (note "encode-private-key :password → ~a" (first (output-lines enc)))
        (check "the OpenSSL backend reads the Ironclad-encrypted key"
               (same-key-p (cp:load-private-key enc :password *password*) leaf-key))
        (check "openssl pkey -passin reads it too: exit 0"
               (eql 0 (openssl-reads (list "pkey" "-in" path "-passin"
                                           (format nil "pass:~a" *password*) "-noout"))))
        (let* ((seen '())
               (r (outcome
                    (handler-bind ((cp:crypto-key-error
                                     (lambda (c)
                                       (push (type-of c) seen)
                                       (note "  ~a → (use-password ~s)" (type-of c) *password*)
                                       (cp:use-password *password* c))))
                      (cp:load-private-key enc :password "wrong-1" :backend ib)))))
          (check "Ironclad: wrong password → crypto-bad-password, the use-password restart loads it"
                 (and (same-key-p r leaf-key) (equal seen '(cp:crypto-bad-password))))))
      (let* ((p12 (cp:encode-pkcs12 :private-key leaf-key :certificate leaf :ca-certificates (list ca)
                                    :password *password* :backend ib))
             (path (save "ironclad-leaf.p12" p12)))
        (multiple-value-bind (key cert extra) (cp:load-pkcs12 p12 :password *password*)
          (note "OpenSSL backend load-pkcs12 → key ~a, cert ~a, ~d CA" key cert (length extra))
          (check "the OpenSSL backend reads the Ironclad PKCS#12 (key, leaf and CA)"
                 (and (same-key-p key leaf-key)
                      (equalp (cp:certificate-der cert) (cp:certificate-der leaf))
                      (= 1 (length extra)))))
        (check "openssl pkcs12 -passin reads it too: exit 0"
               (eql 0 (openssl-reads (list "pkcs12" "-in" path "-passin"
                                           (format nil "pass:~a" *password*) "-noout"))))
        (multiple-value-bind (key cert) (cp:load-pkcs12 (file-octets (tmp-file "leaf.p12"))
                                                        :password *password* :backend ib)
          (check "Ironclad reads the OpenSSL-made leaf.p12 from section 7"
                 (and (same-key-p key (key "ec-p256"))
                      (equalp (cp:certificate-der cert) (cp:certificate-der *leaf*))))))

      (section "signatures across the two backends")
      (dolist (pair `(("Ironclad P-384 key" ,ca-key)
                      ("Ironclad RSA-2048 key" ,rsa-key)
                      ("OpenSSL P-256 key" ,(key "ec-p256"))
                      ("OpenSSL RSA-2048 key" ,(key "rsa-2048"))))
        (destructuring-bind (label sk) pair
          (let* ((msg (utf8 "signed on one backend, checked on the other"))
                 (sig (outcome (cp:sign msg :key sk :backend ib)))
                 (pub (cp:private-key-public-key sk))
                 (ok-openssl (and (not (typep sig 'condition)) (outcome (cp:verify msg sig :key pub))))
                 (sig2 (outcome (cp:sign msg :key sk)))
                 (ok-ironclad (and (not (typep sig2 'condition))
                                   (outcome (cp:verify msg sig2 :key pub :backend ib)))))
            (note "~22a Ironclad signs, OpenSSL verifies → ~a; OpenSSL signs, Ironclad verifies → ~a"
                  label (show ok-openssl) (show ok-ironclad))
            (check (format nil "~a: both directions verify" label)
                   (and (eq t ok-openssl) (eq t ok-ironclad))))))
      (note "Ironclad RSA and ECDSA are not constant-time: a server under load should use crypto-backend-openssl"))

    (section "crypto-backend-openssl with *use-openssl-x509* nil: the shared Lisp code")
    (let* ((ob (crypto-backend-openssl:make-openssl-crypto-backend))
           (results
             (loop for native in '(t nil)
                   collect (let ((crypto-backend-openssl:*use-openssl-x509* native))
                             (let* ((cert (cp:make-self-signed-certificate
                                           k :subject '(("CN" . "toggle")) :days 1 :backend ob))
                                    (enc (cp:encode-private-key k :password *password* :backend ob)))
                               (list native
                                     (cp:verify-certificate-signature cert cert :backend ib)
                                     (same-key-p (cp:load-private-key enc :password *password* :backend ib) k)
                                     (cp:verify-certificate-signature *leaf* *ca* :backend ob)))))))
      (dolist (r results)
        (destructuring-bind (native cert-ok key-ok verify-ok) r
          (note "*use-openssl-x509* ~a: certificate checked by Ironclad ~a, encrypted key read by Ironclad ~a, verify section-2 leaf ~a"
                native cert-ok key-ok verify-ok)))
      (check "both settings make files the other backend reads"
             (every (lambda (r) (every (lambda (x) (eq x t)) (rest r))) results)))

    (section "the README's mix: (defclass both (openssl-crypto-backend ironclad-crypto-backend) ())")
    (let* ((both (make-instance 'openssl+ironclad))
           (cert (outcome (cp:load-certificate pem :backend both)))
           (aead-key (cp:generate-key))
           (sealed (outcome (cp:seal (utf8 "sealed by ironclad") :key aead-key :backend both))))
      (note "load-certificate → ~a" (show cert))
      (note "seal / unseal → ~a"
            (show (outcome (text (cp:unseal sealed :key aead-key :backend both)))))
      (let ((r (outcome (cp:sign (utf8 "msg") :key (key "ec-p256") :backend both))))
        (note "sign with the OpenSSL EC P-256 key (algorithm from the key) → ~a"
              (if (typep r (quote condition)) (show r) (format nil "~d-octet signature (raw r || s)" (length r))))
        (check "ECDSA with an OpenSSL key object works now (crypto-protocol#18) and verifies"
               (and (typep r '(vector (unsigned-byte 8)))
                    (eq t (outcome (cp:verify (utf8 "msg") r :key (cp:private-key-public-key (key "ec-p256"))
                                                             :backend both))))))
      (check "the mixed backend loads certificates and seals data"
             (and (typep cert 'cp:certificate) (not (typep sealed 'condition)))))))
