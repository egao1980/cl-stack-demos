(in-package #:harness-demos-x509)

;;; Sections 6 and 7: PKCS#8 key files (plain, encrypted, traditional) with
;;; the password conditions and the USE-PASSWORD restart, then PKCS#12.

(defun first-line (string) (first (output-lines string)))

(defun same-key-p (a b)
  (and (typep a 'cp:private-key) (typep b 'cp:private-key)
       (equalp (cp:key-der a) (cp:key-der b))))

(defun restart-names (condition)
  (loop for r in (compute-restarts condition)
        for name = (restart-name r)
        when (eq name 'cp:use-password)
          collect (format nil "~a (~a)" name r)))

(defun demo-6 ()
  (banner "6. PKCS#8 key files: plain, encrypted, traditional; password conditions")
  (let* ((k (key "ec-p256"))
         (plain-pem (cp:encode-private-key k))
         (plain-der (cp:encode-private-key k :encoding :der))
         (enc-pem (cp:encode-private-key k :password *password*))
         (enc-der (cp:encode-private-key k :encoding :der :password *password*))
         (trad-ec (cp:encode-private-key k :format :traditional))
         (trad-rsa (cp:encode-private-key (key "rsa-2048") :format :traditional))
         (paths (list (save "leaf-key.pem" plain-pem)
                      (save "leaf-key.der" plain-der)
                      (save "leaf-key-enc.pem" enc-pem)
                      (save "leaf-key-enc.der" enc-der)
                      (save "leaf-key-ec.pem" trad-ec)
                      (save "rsa-key-traditional.pem" trad-rsa))))
    (declare (ignorable paths))
    (save "leaf-pub.pem" (cp:encode-public-key k))
    (save "rsa-key.pem" (cp:encode-private-key (key "rsa-2048")))
    (note "PKCS#8 PEM           ~s" (first-line plain-pem))
    (note "PKCS#8 DER           ~d octets, starts ~a" (length plain-der) (hex (subseq plain-der 0 4) " "))
    (note "encrypted PKCS#8 PEM ~s" (first-line enc-pem))
    (note "encrypted PKCS#8 DER ~d octets" (length enc-der))
    (note "traditional EC       ~s" (first-line trad-ec))
    (note "traditional RSA      ~s" (first-line trad-rsa))
    (note "public key (SPKI)    ~s" (first-line (cp:encode-public-key k)))
    (check "plain PKCS#8 DER = key-der" (equalp plain-der (cp:key-der k)))
    (check "the encrypted file does not contain the plain key"
           (not (search (subseq plain-der 30 50) enc-der)))

    (section "load them back")
    (dolist (case (list (list "PKCS#8 PEM pathname" (pathname (tmp-file "leaf-key.pem")) nil)
                        (list "PKCS#8 DER octets" plain-der nil)
                        (list "encrypted PEM + :password" enc-pem *password*)
                        (list "encrypted DER + :password" enc-der *password*)
                        (list "traditional EC (SEC1)" trad-ec nil)
                        (list "plain PEM, a password given anyway" plain-pem "unused")))
      (destructuring-bind (label data password) case
        (let ((r (outcome (cp:load-private-key data :password password))))
          (note "~36a → ~a" label (show r))
          (check (format nil "~a gives the same key" label) (same-key-p r k)))))
    (let ((r (outcome (cp:load-private-key trad-rsa))))
      (check "traditional RSA (PKCS#1) gives the RSA-2048 key" (same-key-p r (key "rsa-2048"))))
    (let ((pub (cp:load-public-key (pathname (tmp-file "leaf-pub.pem")))))
      (note "load-public-key leaf-pub.pem → ~a" pub)
      (check "load-public-key gives the same SPKI"
             (equalp (cp:key-der pub) (cp:key-der (cp:private-key-public-key k)))))

    (section "no password: crypto-password-required, then the use-password restart")
    (let ((c (outcome (cp:load-private-key enc-pem))))
      (note "no handler → ~a" (show c))
      (check "no password signals crypto-password-required"
             (typep c 'cp:crypto-password-required)))
    (let* ((seen '())
           (r (outcome
                (handler-bind ((cp:crypto-password-required
                                 (lambda (c)
                                   (push (type-of c) seen)
                                   (note "  handler: ~a" (show c))
                                   (note "  restarts: ~{~a~^; ~}" (restart-names c))
                                   (note "  handler: (use-password ~s c)" *password*)
                                   (cp:use-password *password* c))))
                  (cp:load-private-key enc-pem)))))
      (note "→ ~a" (show r))
      (check "handler-bind + use-password loads the key" (and (same-key-p r k) (= 1 (length seen)))))

    (section "wrong passwords: crypto-bad-password, retried through the restart")
    (let ((c (outcome (cp:load-private-key enc-pem :password "wrong-1"))))
      (note ":password \"wrong-1\", no handler → ~a" (show c))
      (check "a wrong password signals crypto-bad-password" (typep c 'cp:crypto-bad-password)))
    (let* ((guesses (list "guess-1" "guess-2" *password*))
           (seen '())
           (r (outcome
                (handler-bind ((cp:crypto-key-error
                                 (lambda (c)
                                   (push (type-of c) seen)
                                   (let ((next (pop guesses)))
                                     (note "  ~a → (use-password ~s)" (type-of c) next)
                                     (cp:use-password next c)))))
                  (cp:load-private-key enc-der)))))
      (note "→ ~a" (show r))
      (check "required, bad, bad, then the right one: the key loads"
             (and (same-key-p r k)
                  (equal (reverse seen) '(cp:crypto-password-required cp:crypto-bad-password
                                          cp:crypto-bad-password)))))

    (section "the interactive restart (what the debugger would offer)")
    (let* ((prompt (make-string-output-stream))
           (*query-io* (make-two-way-stream
                        (make-string-input-stream (format nil "~a~%" *password*)) prompt))
           (r (outcome
                (handler-bind ((cp:crypto-password-required
                                 (lambda (c)
                                   (invoke-restart-interactively
                                    (find-restart 'cp:use-password c)))))
                  (cp:load-private-key enc-pem)))))
      (note "invoke-restart-interactively; *query-io* saw ~s and read the password line"
            (get-output-stream-string prompt))
      (note "→ ~a" (show r))
      (check "the interactive use-password reads the password from *query-io*" (same-key-p r k)))

    (section "edge cases")
    (let ((r (outcome (cp:use-password "x"))))
      (note "use-password with no restart active → ~a" (show r))
      (check "→ crypto-key-error" (typep r 'cp:crypto-key-error)))
    (let ((r (outcome (cp:encode-private-key k :format :traditional :password "x"))))
      (note "encode-private-key :format :traditional :password → ~a" (show r))
      (check "→ crypto-unsupported (encrypted keys are PKCS#8 only)" (typep r 'cp:crypto-unsupported)))
    (let ((r (outcome (cp:load-private-key (cp:encode-certificate *leaf*)))))
      (note "load-private-key of a certificate PEM → ~a" (show r))
      (check "→ crypto-format-error" (typep r 'cp:crypto-format-error)))
    (let ((r (outcome (cp:load-public-key plain-pem))))
      (note "load-public-key of a private key PEM → ~a" (show r)))
    (let ((r (outcome (cp:encode-private-key k :encoding :jwk))))
      (note "encode-private-key :encoding :jwk → ~a" (show r))
      (check "→ type-error" (typep r 'type-error)))))

(defun demo-7 ()
  (banner "7. PKCS#12: write and read a bundle (key, leaf, CA)")
  (let* ((k (key "ec-p256"))
         (p12 (cp:encode-pkcs12 :private-key k :certificate *leaf*
                                :ca-certificates (list *ca*)
                                :password *password* :name "x509-demo"))
         (path (save "leaf.p12" p12)))
    (note "encode-pkcs12 → ~d octets, starts ~a" (length p12) (hex (subseq p12 0 4) " "))
    (multiple-value-bind (key cert extra) (cp:load-pkcs12 (pathname path) :password *password*)
      (note "load-pkcs12 :password → key ~a" key)
      (note "                          cert ~a" cert)
      (note "                          extra ~s" extra)
      (check "same key, same leaf DER, extra = (CA)"
             (and (same-key-p key k)
                  (equalp (cp:certificate-der cert) (cp:certificate-der *leaf*))
                  (= 1 (length extra))
                  (equalp (cp:certificate-der (first extra)) (cp:certificate-der *ca*)))))

    (section "password conditions and use-password")
    (let ((c (outcome (cp:load-pkcs12 p12))))
      (note "no password, no handler → ~a" (show c))
      (check "→ crypto-password-required" (typep c 'cp:crypto-password-required)))
    (let ((c (outcome (cp:load-pkcs12 p12 :password "wrong-1"))))
      (note "\"wrong-1\", no handler → ~a" (show c))
      (check "→ crypto-bad-password" (typep c 'cp:crypto-bad-password)))
    (let* ((guesses (list "wrong-2" *password*))
           (seen '())
           (cert (outcome
                   (nth-value 1 (handler-bind ((cp:crypto-key-error
                                                 (lambda (c)
                                                   (push (type-of c) seen)
                                                   (let ((next (pop guesses)))
                                                     (note "  ~a → (use-password ~s)" (type-of c) next)
                                                     (cp:use-password next c)))))
                                  (cp:load-pkcs12 p12))))))
      (note "→ cert ~a" (show cert))
      (check "required, bad, then right: the bundle loads"
             (and (typep cert 'cp:certificate)
                  (equal (reverse seen) '(cp:crypto-password-required cp:crypto-bad-password)))))

    (section "no password, RSA, edge cases")
    (let* ((open (cp:encode-pkcs12 :private-key (key "rsa-2048") :certificate *rsa-leaf*
                                   :name "rsa"))
           (path (save "rsa-nopass.p12" open)))
      (multiple-value-bind (key cert extra) (outcome (cp:load-pkcs12 (pathname path)))
        (note "encode-pkcs12 without :password → load-pkcs12 without one → ~a, ~a, ~s" key cert extra)
        (check "a bundle without a password loads without one"
               (and (same-key-p key (key "rsa-2048"))
                    (equalp (cp:certificate-der cert) (cp:certificate-der *rsa-leaf*))
                    (null extra)))))
    (let ((r (outcome (cp:load-pkcs12 (cp:certificate-der *leaf*) :password *password*))))
      (note "load-pkcs12 of a certificate DER → ~a" (show r))
      (check "→ crypto-format-error" (typep r 'cp:crypto-format-error)))
    (let ((r (outcome (multiple-value-list
                       (cp:load-pkcs12 (cp:encode-pkcs12 :certificate *ca* :password *password*)
                                       :password *password*)))))
      (note "a certificate-only bundle → ~a" (show r)))))
