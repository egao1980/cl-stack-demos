(in-package #:harness-demos-x509)

;;; Section 10: the same calls on crypto-backend-ironclad, the default
;;; backend, which has no X.509 or key-file methods today.

(defun ironclad-backend ()
  (crypto-backend-ironclad:make-ironclad-crypto-backend))

(defclass openssl+ironclad (crypto-backend-openssl:openssl-crypto-backend
                            crypto-backend-ironclad:ironclad-crypto-backend)
  ()
  (:documentation "The mix the crypto-backend-openssl README shows."))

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
             ("encode-pkcs12" ,(lambda () (cp:encode-pkcs12 :private-key k :certificate *leaf* :backend ib)))
             ("generate-key-pair :ed25519" ,(lambda () (cp:generate-key-pair :ed25519 :backend ib)))
             ("generate-key-pair :ecdsa-p256-sha256" ,(lambda () (cp:generate-key-pair :ecdsa-p256-sha256 :backend ib)))
             ("generate-key-pair :ec" ,(lambda () (cp:generate-key-pair :ec :backend ib)))
             ("generate-key-pair :rsa" ,(lambda () (cp:generate-key-pair :rsa :backend ib)))
             ("generate-key-pair :rsa-pss-sha256 :bits 3072" ,(lambda () (cp:generate-key-pair :rsa-pss-sha256 :bits 3072 :backend ib)))))
         (unsupported 0))
    (note "backend ~a" ib)
    (dolist (c calls)
      (destructuring-bind (label fn) c
        (let ((r (outcome (funcall fn))))
          (when (typep r 'cp:crypto-unsupported) (incf unsupported))
          (note "~44a → ~a" label (show r)))))
    (check (format nil "~d of ~d calls signal crypto-unsupported (encode :der and the fingerprint need no backend method)"
                   unsupported (length calls))
           (= unsupported 12))
    (let ((r (outcome (cp:generate-key-pair :rsa-pss-sha256 :bits 3072 :backend ib))))
      (check (format nil ":bits 3072 gives a 3072-bit Ironclad RSA key (got ~a; crypto-backend-ironclad 0.2.3)"
                     (type-of r))
             (and (typep r 'ironclad:rsa-private-key)
                  (= 3072 (integer-length
                           (getf (ironclad:destructure-private-key r) :n))))))
    (let ((r (outcome (cp:generate-key-pair :ecdsa-p256-sha256 :curve :p-384 :backend ib))))
      (check (format nil "an option Ironclad can't use (:curve) is crypto-unsupported (got ~a)"
                     (type-of r))
             (typep r 'cp:crypto-unsupported)))

    (section "an Ironclad key in the X.509 calls")
    (let ((sk (cp:generate-key-pair :ed25519 :backend ib)))
      (note "ironclad :ed25519 private key → ~a" (type-of sk))
      (note "make-self-signed-certificate with it (openssl backend) → ~a"
            (show (outcome (cp:make-self-signed-certificate sk :subject '(("CN" . "x")))))))

    (section "the README's mix: (defclass both (openssl-crypto-backend ironclad-crypto-backend) ())")
    (let* ((both (make-instance 'openssl+ironclad))
           (cert (outcome (cp:load-certificate pem :backend both)))
           (aead-key (cp:generate-key))
           (sealed (outcome (cp:seal (utf8 "sealed by ironclad") :key aead-key :backend both))))
      (note "load-certificate → ~a" (show cert))
      (note "seal / unseal (ironclad AEAD) → ~a"
            (show (outcome (text (cp:unseal sealed :key aead-key :backend both)))))
      (note "generate-key-pair :ed25519 → ~a (OpenSSL's method comes first)"
            (show (outcome (cp:generate-key-pair :ed25519 :backend both))))
      (let* ((sk (cp:generate-key-pair :ed25519 :backend both))
             (r (outcome (cp:sign (utf8 "msg") :algorithm :ed25519 :key sk :backend both))))
        (note "sign :ed25519 with that key → ~a" (show r))
        (check "sign :ed25519 with an OpenSSL PRIVATE-KEY works (crypto-backend-openssl 0.2.0) and verifies"
               (and (typep r '(vector (unsigned-byte 8)))
                    (eq t (outcome (cp:verify (utf8 "msg") r :key (cp:private-key-public-key sk)
                                                             :backend both))))))
      (let ((r (outcome (cp:sign (utf8 "msg") :key (key "ec-p256") :backend both))))
        (note "sign with the OpenSSL EC P-256 key (algorithm from the key) → ~a" (show r))
        (check "ECDSA with an OpenSSL key is still crypto-unsupported (crypto-protocol#18)"
               (typep r 'cp:crypto-unsupported)))
      (check "the mixed backend loads certificates and seals data"
             (and (typep cert 'cp:certificate) (not (typep sealed 'condition)))))))
