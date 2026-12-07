(in-package #:harness-demos-x509)

;;; Sections 1 to 5: keys, a CA and its leaves, the certificate readers, PEM
;;; and DER, signature checks. Everything is made fresh in each run.

(defvar *keys* '() "Alist name → PRIVATE-KEY from section 1.")
(defvar *ca* nil)
(defvar *leaf* nil)
(defvar *rsa-leaf* nil)
(defvar *ed-cert* nil)

(defparameter *password* "demo-password-1"
  "Made-up password for the demo's own throwaway keys and bundles.")

(defun key (name) (cdr (assoc name *keys* :test #'string=)))

(defun key-line (k)
  (format nil "~(~a~)~@[ ~d bits~]~@[ curve ~(~a~)~]"
          (cp:key-algorithm k) (cp:key-size k) (cp:key-curve k)))

;;; ------------------------------------------------------------------
;;; 1. Keys

(defparameter *key-specs*
  '(("rsa-2048" (:rsa :bits 2048) :rsa 2048 nil)
    ("rsa-3072" (:rsa) :rsa 3072 nil)          ; default since crypto-protocol 0.4.0
    ("ec-p256" (:ec :curve :p-256) :ec 256 :p-256)
    ("ec-p384" (:ec) :ec 384 :p-384)           ; default since crypto-protocol 0.4.0
    ("ed25519" (:ed25519) :ed25519 nil nil)
    ("ed448" (:ed448) :ed448 nil nil)))

(defun demo-1 ()
  (banner "1. generate-key-pair: RSA, EC P-256 / P-384, Ed25519, Ed448")
  (note "~10a ~38a ~30a ~6a ~5a ~4a" "name" "call" "private key" "pkcs8" "spki" "ms")
  (dolist (spec *key-specs*)
    (destructuring-bind (name args alg bits curve) spec
      (let ((t0 (now)))
        (multiple-value-bind (sk pk) (apply #'cp:generate-key-pair args)
          (push (cons name sk) *keys*)
          (note "~10a ~38a ~30a ~6d ~5d ~4d"
                name (format nil "(generate-key-pair ~{~s~^ ~})" args) sk
                (length (cp:key-der sk)) (length (cp:key-der pk)) (round (* 1000 (- (now) t0))))
          (unless (and (eq alg (cp:key-algorithm sk))
                       (or (null bits) (eql bits (cp:key-size sk)))
                       (eq curve (cp:key-curve sk))
                       (eq pk (cp:private-key-public-key sk))
                       (typep pk 'cp:public-key))
            (check (format nil "~a has algorithm ~s, size ~s, curve ~s" name alg bits curve) nil)))))
    (setf *keys* (reverse *keys*)))
  (check "every key has the algorithm, size and curve asked for; the second value is its public key" t)
  (note "Ed25519 / Ed448 key-size: ~s / ~s"
        (cp:key-size (key "ed25519")) (cp:key-size (key "ed448")))
  (let ((again (cp:generate-key-pair :ec)))
    (check "two fresh P-256 keys differ"
           (not (equalp (cp:key-der again) (cp:key-der (key "ec-p256"))))))

  (section "edge cases")
  (dolist (args '((:dsa) (:ec :curve :p-999) (:x25519)))
    (note "(generate-key-pair ~{~s~^ ~}) → ~a" args (show (outcome (apply #'cp:generate-key-pair args)))))
  (check "an algorithm the backend does not make signals crypto-unsupported"
         (typep (outcome (cp:generate-key-pair :dsa)) 'cp:crypto-unsupported)))

;;; ------------------------------------------------------------------
;;; 2. A CA and three certificates

(defparameter *ca-name*
  '(("C" . "NL") ("O" . "x509 demo") ("CN" . "x509 demo root CA")))

(defparameter *leaf-sans*
  '((:dns "localhost") (:dns "x509-demo.test") (:ip "127.0.0.1") (:ip "::1")))

(defun demo-2 ()
  (banner "2. make-certificate: a root CA (P-384) and leaves signed by it")
  (setf *ca* (cp:make-self-signed-certificate
              (key "ec-p384")
              :subject *ca-name* :ca t :path-length 0
              :key-usage '(:key-cert-sign :crl-sign :digital-signature)
              :hash :sha384 :days 30))
  (note "CA          ~a" *ca*)
  (setf *leaf* (cp:make-certificate
                :subject '(("O" . "x509 demo") ("CN" . "localhost"))
                :issuer *ca*
                :public-key (cp:private-key-public-key (key "ec-p256"))
                :signing-key (key "ec-p384")
                :serial-number #x5eed0001
                :subject-alt-names *leaf-sans*
                :key-usage '(:digital-signature)
                :extended-key-usage '(:server-auth :client-auth)
                :hash :sha384 :days 7))
  (note "EC leaf     ~a  (P-256 key, signed by the CA)" *leaf*)
  (setf *rsa-leaf* (cp:make-certificate
                    :subject '(("CN" . "rsa.x509-demo.test"))
                    :issuer *ca*
                    :public-key (cp:private-key-public-key (key "rsa-2048"))
                    :signing-key (key "ec-p384")
                    :subject-alt-names '((:dns "rsa.x509-demo.test"))
                    :key-usage '(:digital-signature :key-encipherment)
                    :extended-key-usage '(:server-auth)
                    :days 7))
  (note "RSA leaf    ~a  (RSA-2048 key, signed by the CA)" *rsa-leaf*)
  (setf *ed-cert* (cp:make-self-signed-certificate
                   (key "ed25519")
                   :subject '(("CN" . "ed25519 self-signed"))
                   :subject-alt-names '((:uri "urn:x509-demo:ed25519"))
                   :days 1))
  (note "Ed25519     ~a  (self-signed)" *ed-cert*)
  (check "four certificates built" (every (lambda (c) (typep c 'cp:certificate))
                                          (list *ca* *leaf* *rsa-leaf* *ed-cert*)))

  (section "edge cases")
  (let ((r (outcome (cp:make-certificate :public-key (cp:private-key-public-key (key "ec-p256"))
                                         :signing-key (key "ec-p384")))))
    (note "make-certificate without :subject → ~a" (show r))
    (check "no :subject signals crypto-error" (typep r 'cp:crypto-error)))
  (let ((r (outcome (cp:make-certificate :subject '(("CN" . "x"))
                                         :public-key (key "ec-p256")
                                         :signing-key (key "ec-p384")))))
    (note ":public-key given a private key → ~a" (show r))
    (check "a private key as :public-key is a type-error" (typep r 'type-error))))

;;; ------------------------------------------------------------------
;;; 3. Certificate readers

(defun san-line (sans)
  (format nil "~{~a~^, ~}"
          (mapcar (lambda (s) (format nil "~a:~a" (symbol-name (first s)) (second s))) sans)))

(defun print-certificate (label c)
  (section label)
  (note "version          ~d" (cp:certificate-version c))
  (note "serial-number    ~d (#x~(~x~))" (cp:certificate-serial-number c) (cp:certificate-serial-number c))
  (note "subject          ~s" (cp:certificate-subject c))
  (note "subject-string   ~a" (cp:certificate-subject-string c))
  (note "issuer-string    ~a" (cp:certificate-issuer-string c))
  (note "not-before       ~a" (iso-time (cp:certificate-not-before c)))
  (note "not-after        ~a" (iso-time (cp:certificate-not-after c)))
  (note "subject-alt-names ~s" (cp:certificate-subject-alt-names c))
  (note "key-usage        ~s" (cp:certificate-key-usage c))
  (note "extended-key-usage ~s" (cp:certificate-extended-key-usage c))
  (note "ca-p / path-length ~s / ~s" (cp:certificate-ca-p c) (cp:certificate-path-length c))
  (note "signature-algorithm ~s (~a)" (cp:certificate-signature-algorithm c)
        (cp:certificate-signature-algorithm-oid c))
  (note "public-key       ~a" (cp:certificate-public-key c))
  (note "fingerprint sha256 ~a" (hex (cp:certificate-fingerprint c) ":"))
  (note "fingerprint sha1   ~a" (hex (cp:certificate-fingerprint c :algorithm :sha1) ":"))
  (note "DER              ~d octets" (length (cp:certificate-der c))))

(defun demo-3 ()
  (banner "3. Certificate readers and fingerprints")
  (print-certificate "the CA" *ca*)
  (print-certificate "the EC leaf" *leaf*)
  (print-certificate "the RSA leaf" *rsa-leaf*)
  (print-certificate "the Ed25519 self-signed certificate" *ed-cert*)

  (section "checks")
  (check "leaf issuer-string = CA subject-string"
         (equal (cp:certificate-issuer-string *leaf*) (cp:certificate-subject-string *ca*)))
  (check "subject-string is RFC 4514, most specific first: CN=x509 demo root CA,O=x509 demo,C=NL"
         (equal (cp:certificate-subject-string *ca*) "CN=x509 demo root CA,O=x509 demo,C=NL"))
  (check "subject alist keeps DER order" (equal (cp:certificate-subject *ca*) *ca-name*))
  (check "serial #x5eed0001 kept" (eql #x5eed0001 (cp:certificate-serial-number *leaf*)))
  (check "certificate-dns-names → (\"localhost\" \"x509-demo.test\")"
         (equal (cp:certificate-dns-names *leaf*) '("localhost" "x509-demo.test")))
  (let ((sans (cp:certificate-subject-alt-names *leaf*)))
    (check "DNS and IPv4 SANs come back as given"
           (equal (subseq sans 0 3) (subseq *leaf-sans* 0 3)))
    (check "the IPv6 SAN is the same address (ip-protocol:ip-equal)"
           (ip-protocol:ip-equal (ip-protocol:parse-ip (second (fourth sans)))
                                 (ip-protocol:parse-ip "::1")))
    (check (format nil "the IPv6 SAN reads back as \"::1\" (got ~s, RFC 5952 since ip-protocol 0.1.1)" (second (fourth sans)))
           (equal (second (fourth sans)) "::1")))
  (check "CA: ca-p T, path-length 0; leaf: ca-p NIL"
         (and (cp:certificate-ca-p *ca*) (eql 0 (cp:certificate-path-length *ca*))
              (not (cp:certificate-ca-p *leaf*))))
  (check "leaf validity is 7 days"
         (= (* 7 86400) (- (cp:certificate-not-after *leaf*) (cp:certificate-not-before *leaf*))))
  (let ((now (get-universal-time)))
    (note "certificate-valid-at-p leaf: now ~s, +8 days ~s, -1 hour ~s"
          (cp:certificate-valid-at-p *leaf* now)
          (cp:certificate-valid-at-p *leaf* (+ now (* 8 86400)))
          (cp:certificate-valid-at-p *leaf* (- now 3600)))
    (check "valid now, not after not-after, not before not-before"
           (and (cp:certificate-valid-at-p *leaf* now)
                (not (cp:certificate-valid-at-p *leaf* (+ now (* 8 86400))))
                (not (cp:certificate-valid-at-p *leaf* (- now 3600))))))
  (note "certificate-self-issued-p: CA ~s, leaf ~s, Ed25519 ~s"
        (cp:certificate-self-issued-p *ca*) (cp:certificate-self-issued-p *leaf*)
        (cp:certificate-self-issued-p *ed-cert*))
  (check "self-issued: CA and Ed25519 yes, leaf no"
         (and (cp:certificate-self-issued-p *ca*) (cp:certificate-self-issued-p *ed-cert*)
              (not (cp:certificate-self-issued-p *leaf*))))
  (check "fingerprint = sha256 of the DER (32 octets); sha1 is 20"
         (and (equalp (cp:certificate-fingerprint *leaf*) (cp:digest (cp:certificate-der *leaf*)))
              (= 32 (length (cp:certificate-fingerprint *leaf*)))
              (= 20 (length (cp:certificate-fingerprint *leaf* :algorithm :sha1)))))
  (check "the leaf's public key is the P-256 key's (same SPKI DER)"
         (equalp (cp:key-der (cp:certificate-public-key *leaf*))
                 (cp:key-der (cp:private-key-public-key (key "ec-p256")))))
  (check "signature algorithms: CA ecdsa-with-SHA384 (:hash :sha384), RSA leaf ecdsa-with-SHA384 (no :hash: follows the P-384 CA key since crypto-protocol 0.4.0), Ed25519"
         (equal (list (cp:certificate-signature-algorithm-oid *ca*)
                      (cp:certificate-signature-algorithm-oid *rsa-leaf*)
                      (cp:certificate-signature-algorithm-oid *ed-cert*))
                '("1.2.840.10045.4.3.3" "1.2.840.10045.4.3.3" "1.3.101.112"))))

;;; ------------------------------------------------------------------
;;; 4. PEM and DER

(defun demo-4 ()
  (banner "4. PEM and DER: write, read back, bundles, bad input")
  (let* ((pem (cp:encode-certificate *leaf*))
         (der (cp:encode-certificate *leaf* :encoding :der))
         (pem-path (save "leaf.pem" pem))
         (der-path (save "leaf.der" der))
         (ca-path (save "ca.pem" (cp:encode-certificate *ca*)))
         (chain-path (save "chain.pem" (concatenate 'string pem (cp:encode-certificate *ca*)))))
    (declare (ignore ca-path))
    (note "encode-certificate :pem, first line ~s, ~d lines"
          (first (output-lines pem)) (length (output-lines pem)))
    (note "encode-certificate :der, first octets ~a (SEQUENCE)" (hex (subseq der 0 4) " "))
    (let ((from (list (cons "PEM pathname" (cp:load-certificate (pathname pem-path)))
                      (cons "DER pathname" (cp:load-certificate (pathname der-path)))
                      (cons "PEM string" (cp:load-certificate pem))
                      (cons "DER octets" (cp:load-certificate der))
                      (cons "DER octets, :format :der" (cp:load-certificate der :format :der))
                      (cons "PEM octets, :format :pem" (cp:load-certificate (file-octets pem-path) :format :pem)))))
      (dolist (f from)
        (note "load-certificate from ~25a → ~a" (car f) (cdr f)))
      (check "all six reads give the same DER bytes"
             (every (lambda (f) (equalp der (cp:certificate-der (cdr f)))) from)))
    (check "encode-pem \"CERTIFICATE\" of the DER = encode-certificate :pem"
           (string= pem (cp:encode-pem "CERTIFICATE" der)))

    (section "bundles")
    (let ((certs (cp:load-certificates (pathname chain-path))))
      (note "load-certificates chain.pem → ~d: ~{~a~^, ~}" (length certs) certs)
      (check "chain.pem holds leaf then CA" (and (= 2 (length certs))
                                                 (equalp (cp:certificate-der (second certs))
                                                         (cp:certificate-der *ca*)))))
    (let* ((mixed (concatenate 'string
                               (cp:encode-public-key (key "ed25519"))
                               (cp:encode-certificate *ed-cert*)
                               (cp:encode-private-key (key "ed25519"))))
           (blocks (cp:decode-pem mixed)))
      (note "decode-pem of public key + certificate + private key → ~{~s~^, ~}"
            (mapcar (lambda (b) (format nil "~a (~d octets)" (car b) (length (cdr b)))) blocks))
      (check "decode-pem labels: PUBLIC KEY, CERTIFICATE, PRIVATE KEY"
             (equal (mapcar #'car blocks) '("PUBLIC KEY" "CERTIFICATE" "PRIVATE KEY")))
      (let ((certs (cp:load-certificates mixed)))
        (note "load-certificates of the same text → ~d certificate(s): ~{~a~}" (length certs) certs)
        (check "load-certificates skips the non-certificate blocks" (= 1 (length certs)))))

    (section "bad input")
    (dolist (case (list (list "plain text \"hello\"" "hello")
                        (list "a PEM key, no certificate" (cp:encode-public-key (key "ec-p256")))
                        (list "DER cut to 100 octets" (subseq der 0 100))
                        (list "PEM text with :format :der" pem)
                        (list "non-ASCII string" "-----BEGIN CERTIFICATE-----ü")
                        (list "empty octets" (make-array 0 :element-type '(unsigned-byte 8)))))
      (destructuring-bind (label data) case
        (let ((r (outcome (if (search ":format :der" label)
                              (cp:load-certificate data :format :der)
                              (cp:load-certificate data)))))
          (note "~30a → ~a" label (show r))
          (check (format nil "~a signals crypto-format-error" label)
                 (typep r 'cp:crypto-format-error)))))))

;;; ------------------------------------------------------------------
;;; 5. Signature checks

(defun tamper (octets old new)
  "A copy of OCTETS with the first occurrence of the ASCII string OLD replaced by NEW."
  (let* ((copy (copy-seq octets))
         (at (search (map 'vector #'char-code old) copy)))
    (replace copy (map 'vector #'char-code new) :start1 at)
    copy))

(defun verify-line (label cert issuer)
  (let ((r (outcome (cp:verify-certificate-signature cert issuer))))
    (note "~48a → ~a" label (show r))
    r))

(defun demo-5 ()
  (banner "5. verify-certificate-signature: good, wrong issuer, tampered")
  (let ((results
          (list (verify-line "EC leaf, issuer the CA certificate" *leaf* *ca*)
                (verify-line "RSA leaf, issuer the CA certificate" *rsa-leaf* *ca*)
                (verify-line "EC leaf, issuer the CA public key" *leaf*
                             (cp:private-key-public-key (key "ec-p384")))
                (verify-line "CA, issuer itself" *ca* *ca*)
                (verify-line "Ed25519, issuer itself" *ed-cert* *ed-cert*))))
    (check "all five good signatures verify (T)" (every (lambda (r) (eq r t)) results)))

  (section "wrong issuer")
  (let ((results (list (verify-line "EC leaf, issuer the EC leaf itself" *leaf* *leaf*)
                       (verify-line "EC leaf, issuer the Ed25519 certificate" *leaf* *ed-cert*)
                       (verify-line "CA, issuer the RSA leaf" *ca* *rsa-leaf*))))
    (check "each signals crypto-authentication-error"
           (every (lambda (r) (typep r 'cp:crypto-authentication-error)) results)))

  (section "tampered")
  (let* ((der (cp:certificate-der *leaf*))
         (tbs (tamper der "x509-demo.test" "x509-dema.test"))
         (sig (let ((c (copy-seq der))) (setf (aref c (- (length c) 3)) (logxor #x01 (aref c (- (length c) 3)))) c)))
    (let ((c (outcome (cp:load-certificate tbs))))
      (note "one SAN letter changed (x509-demo.test → x509-dema.test), DER still parses:")
      (note "  SANs ~s" (if (typep c 'cp:certificate) (cp:certificate-subject-alt-names c) c))
      (note "  sha256 ~a…  (was ~a…)" (subseq (hex (cp:certificate-fingerprint c)) 0 16)
            (subseq (hex (cp:certificate-fingerprint *leaf*)) 0 16))
      (let ((r (verify-line "  tampered TBS, issuer the CA" c *ca*)))
        (check "tampered TBS → crypto-authentication-error" (typep r 'cp:crypto-authentication-error))))
    (let* ((c (outcome (cp:load-certificate sig))))
      (note "one bit flipped near the end of the signature:")
      (if (typep c 'cp:certificate)
          (let ((r (verify-line "  tampered signature, issuer the CA" c *ca*)))
            (check "tampered signature → crypto-authentication-error"
                   (typep r 'cp:crypto-authentication-error)))
          (progn (note "  load-certificate → ~a" (show c))
                 (check "tampered signature is refused" (typep c 'cp:crypto-error)))))))
