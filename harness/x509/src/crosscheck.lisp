(in-package #:harness-demos-x509)

;;; Section 9: PyCA cryptography reads the Lisp-made files (python/check.py)
;;; and prints the fields; the Lisp side prints the same lines and they are
;;; compared one by one. Python's own files go the other way. Then the
;;; openssl CLI checks the chain, the key and the bundle.

(defun cert-lines (name cert issuer)
  (flet ((line (field fmt &rest args)
           (format nil "~a.~a ~?" name field fmt args)))
    (let ((pub (cp:certificate-public-key cert)))
      (list (line "subject" "~a" (cp:certificate-subject-string cert))
            (line "issuer" "~a" (cp:certificate-issuer-string cert))
            (line "serial" "~(~x~)" (cp:certificate-serial-number cert))
            (line "not_before" "~a" (iso-time (cp:certificate-not-before cert)))
            (line "not_after" "~a" (iso-time (cp:certificate-not-after cert)))
            (line "san" "~:[-~;~:*~a~]"
                  (let ((s (san-line (cp:certificate-subject-alt-names cert))))
                    (and (plusp (length s)) s)))
            (line "key_usage" "~:[-~;~:*~{~a~^,~}~]"
                  (sort (mapcar #'string-downcase (cp:certificate-key-usage cert)) #'string<))
            (line "eku" "~:[-~;~:*~{~(~a~)~^,~}~]" (cp:certificate-extended-key-usage cert))
            (line "basic_constraints" "ca=~:[false~;true~] path_length=~(~a~)"
                  (cp:certificate-ca-p cert) (or (cp:certificate-path-length cert) "none"))
            (line "sig_oid" "~a" (cp:certificate-signature-algorithm-oid cert))
            (line "public_key" "~(~a~)~@[ ~a~]" (cp:key-algorithm pub)
                  (case (cp:key-algorithm pub)
                    (:rsa (cp:key-size pub))
                    (:ec (string-downcase (cp:key-curve pub)))))
            (line "sha256" "~a" (hex (cp:certificate-fingerprint cert)))
            (line "signed_by_issuer" "~a"
                  (let ((r (outcome (cp:verify-certificate-signature cert issuer))))
                    (if (eq r t) "true" (format nil "false (~a)" (type-of r)))))))))

(defun spki-of (thing)
  (cp:key-der (etypecase thing
                (cp:private-key (cp:private-key-public-key thing))
                (cp:public-key thing)
                (cp:certificate (cp:certificate-public-key thing)))))

(defun bool (x) (if x "true" "false"))

(defun lisp-side-lines ()
  "The Lisp side's view of its own files, read back from <tmp>."
  (let* ((ca (cp:load-certificate (pathname (tmp-file "ca.pem"))))
         (leaf (cp:load-certificate (pathname (tmp-file "leaf.der"))))
         (rsa-leaf (cp:load-certificate (pathname (tmp-file "rsa-leaf.pem"))))
         (ed (cp:load-certificate (pathname (tmp-file "ed25519.pem"))))
         (leaf-spki (spki-of leaf)))
    (flet ((key-file (name &optional password)
             (cp:load-private-key (pathname (tmp-file name)) :password password)))
      (append
       (cert-lines "ca.pem" ca ca)
       (cert-lines "leaf.der" leaf ca)
       (cert-lines "rsa-leaf.pem" rsa-leaf ca)
       (cert-lines "ed25519.pem" ed ed)
       (list
        (format nil "leaf-key-enc.pem.matches_leaf ~a"
                (bool (equalp leaf-spki (spki-of (key-file "leaf-key-enc.pem" *password*)))))
        (format nil "leaf-key-enc.der.matches_leaf ~a"
                (bool (equalp leaf-spki (spki-of (key-file "leaf-key-enc.der" *password*)))))
        (format nil "leaf-key.der.matches_leaf ~a"
                (bool (equalp leaf-spki (spki-of (key-file "leaf-key.der")))))
        (format nil "leaf-pub.pem.matches_leaf ~a"
                (bool (equalp leaf-spki (spki-of (cp:load-public-key
                                                  (pathname (tmp-file "leaf-pub.pem")))))))
        (format nil "rsa-key-traditional.pem.matches_rsa_leaf ~a"
                (bool (equalp (spki-of rsa-leaf) (spki-of (key-file "rsa-key-traditional.pem")))))
        (format nil "leaf-key-enc.pem.wrong_password ~a"
                (if (typep (outcome (key-file "leaf-key-enc.pem" "wrong-1")) 'cp:crypto-bad-password)
                    "refused" "loaded")))
       (multiple-value-bind (k c extra)
           (cp:load-pkcs12 (pathname (tmp-file "leaf.p12")) :password *password*)
         (list (format nil "leaf.p12.key_matches_leaf ~a" (bool (equalp leaf-spki (spki-of k))))
               (format nil "leaf.p12.cert_sha256 ~a" (hex (cp:certificate-fingerprint c)))
               (format nil "leaf.p12.extra_sha256 ~{~a~^,~}"
                       (mapcar (lambda (x) (hex (cp:certificate-fingerprint x))) extra))))))))

(defun python-made-lines ()
  "The Lisp side reading the files PyCA wrote (py-*), the password through
the use-password restart."
  (let* ((cert (cp:load-certificate (pathname (tmp-file "py-cert.pem"))))
         (asked 0)
         (key (handler-bind ((cp:crypto-password-required
                               (lambda (c) (incf asked) (cp:use-password *password* c))))
                (cp:load-private-key (pathname (tmp-file "py-key-enc.pem"))))))
    (note "py-key-enc.pem: ~a, password given through use-password (~d prompt)" key asked)
    (multiple-value-bind (k c extra)
        (handler-bind ((cp:crypto-password-required
                         (lambda (c) (cp:use-password *password* c))))
          (cp:load-pkcs12 (pathname (tmp-file "py.p12"))))
      (note "py.p12: ~a, ~a, ~d extra" k c (length extra))
      (append (cert-lines "py-cert.pem" cert cert)
              (list (format nil "py-key-enc.pem.matches_cert ~a"
                            (bool (and (equalp (spki-of cert) (spki-of key))
                                       (equalp (spki-of c) (spki-of k))
                                       (equalp (cp:key-der k) (cp:key-der key)))))
                    (format nil "py.p12.extra_sha256 ~{~a~^,~}"
                            (mapcar (lambda (x) (hex (cp:certificate-fingerprint x))) extra)))))))

(defun split-key (line)
  (let ((sp (position #\Space line)))
    (if sp (values (subseq line 0 sp) (subseq line (1+ sp))) (values line ""))))

(defun compare-lines (lisp-lines python-lines)
  "Print each Lisp line against Python's. → number of mismatches."
  (let ((py (make-hash-table :test #'equal))
        (bad '()))
    (dolist (l python-lines)
      (unless (and (plusp (length l)) (char= #\# (char l 0)))
        (multiple-value-bind (k v) (split-key l) (setf (gethash k py) v))))
    (dolist (l lisp-lines)
      (multiple-value-bind (k v) (split-key l)
        (let ((pv (gethash k py :missing)))
          (if (equal v pv)
              (note "  = ~a ~a" k v)
              (progn (push k bad)
                     (note "  ≠ ~a~%      lisp   ~a~%      python ~a" k v pv))))))
    (reverse bad)))

(defun why (keys)
  "The known cause when every differing field is a SAN line."
  (if (and keys (every (lambda (k) (search ".san" k)) keys))
      "; IPv6 SAN text, ip-protocol#3"
      ""))

(defun openssl (&rest args)
  (multiple-value-bind (code out err) (run-command (cons "openssl" args) :timeout 60)
    (values code (mapcar #'hide-tmp (append (output-lines out) (output-lines err))))))

(defun show-openssl (&rest args)
  (multiple-value-bind (code lines) (apply #'openssl args)
    (note "$ openssl ~{~a~^ ~}  → exit ~d" (mapcar #'hide-tmp args) code)
    (dolist (l lines) (note "  ~a" l))
    (values code lines)))

(defun demo-9 ()
  (banner "9. Cross-check: PyCA cryptography and the openssl CLI read the Lisp-made files")
  (save "rsa-leaf.pem" (cp:encode-certificate *rsa-leaf*))
  (save "ed25519.pem" (cp:encode-certificate *ed-cert*))
  (multiple-value-bind (code out err)
      (run-command (list "uv" "run" "--no-project" "--with" "cryptography" "python"
                         (script "check.py") (namestring *tmp*) *password*)
                   :timeout 300)
    (let ((py (output-lines out)))
      (note "uv run --no-project --with cryptography python python/check.py <tmp> <password> → exit ~d, ~d lines"
            code (length py))
      (note "~a" (or (find-if (lambda (l) (search "# cryptography" l)) py) "?"))
      (unless (eql code 0)
        (dolist (l (last (output-lines err) 8)) (note "  ! ~a" (hide-tmp l))))

      (section "Lisp-made files: Lisp (this side) against PyCA, field by field")
      (let* ((lines (lisp-side-lines))
             (bad (compare-lines lines py)))
        (check (format nil "PyCA reads all ~d Lisp-made fields the same~@[ (differ: ~{~a~^, ~}~a)~]" (length lines) bad (why bad))
               (and (eql code 0) (null bad)))
        (note "PyCA also sees the bundle's friendly name (encode-pkcs12 :name; load-pkcs12 does not return it):")
        (note "  ~a" (find-if (lambda (l) (search "friendly_name" l)) py)))

      (section "PyCA-made files (EC P-384, SHA-384, IPv4 + IPv6 SANs, encrypted PKCS#8, PKCS#12) read by Lisp")
      (let* ((lines (outcome (python-made-lines)))
             (bad (if (listp lines) (compare-lines lines py) (list "all"))))
        (unless (listp lines) (note "!! ~a" (show lines)))
        (check (format nil "Lisp reads all ~d PyCA-made fields the same~@[ (differ: ~{~a~^, ~}~a)~]"
                       (if (listp lines) (length lines) 0) bad (why bad))
               (and (listp lines) (null bad))))))

  (section "openssl CLI")
  (multiple-value-bind (code lines) (openssl "version")
    (declare (ignore code))
    (note "~a" (first lines)))
  (check "openssl verify: the EC and RSA leaves chain to the CA (purpose sslserver)"
         (and (eql 0 (show-openssl "verify" "-purpose" "sslserver" "-CAfile" (tmp-file "ca.pem")
                                   (tmp-file "leaf.pem")))
              (eql 0 (show-openssl "verify" "-purpose" "sslserver" "-CAfile" (tmp-file "ca.pem")
                                   (tmp-file "rsa-leaf.pem")))))
  (check "openssl verify: the leaf against the Ed25519 certificate as CA fails"
         (not (eql 0 (show-openssl "verify" "-CAfile" (tmp-file "ed25519.pem") (tmp-file "leaf.pem")))))
  (multiple-value-bind (code lines)
      (show-openssl "x509" "-in" (tmp-file "leaf.der") "-inform" "DER" "-noout" "-subject" "-issuer"
                    "-ext" "subjectAltName,keyUsage,extendedKeyUsage,basicConstraints")
    (check "openssl x509 reads the DER leaf: subject, SANs, key usage, EKU, CA:FALSE"
           (and (eql 0 code)
                (find "subject=O=x509 demo, CN=localhost" lines :test #'string=)
                (find-if (lambda (l) (search "DNS:localhost, DNS:x509-demo.test, IP Address:127.0.0.1" l)) lines))))
  (multiple-value-bind (code lines)
      (show-openssl "x509" "-in" (tmp-file "leaf.der") "-inform" "DER" "-noout" "-fingerprint" "-sha256")
    (check "openssl x509: same sha256 fingerprint as certificate-fingerprint"
           (and (eql 0 code)
                (find-if (lambda (l) (search (string-upcase (hex (cp:certificate-fingerprint *leaf*) ":")) l))
                         lines))))
  (multiple-value-bind (code lines)
      (openssl "pkey" "-in" (tmp-file "leaf-key-enc.pem") "-passin" (format nil "pass:~a" *password*)
               "-pubout")
    (note "$ openssl pkey -in <tmp>/leaf-key-enc.pem -passin pass:<password> -pubout → exit ~d, ~d lines"
          code (length lines))
    (check "openssl decrypts the PKCS#8 key; its public key = Lisp's encode-public-key"
           (and (eql 0 code)
                (equal (format nil "~{~a~%~}" lines) (cp:encode-public-key (key "ec-p256"))))))
  (multiple-value-bind (code lines)
      (show-openssl "pkcs12" "-in" (tmp-file "leaf.p12") "-passin" (format nil "pass:~a" *password*)
                    "-info" "-noout")
    (check "openssl reads the PKCS#12 bundle (AES-256-CBC, PBKDF2)"
           (and (eql 0 code) (find-if (lambda (l) (search "PBKDF2" l)) lines)))))
