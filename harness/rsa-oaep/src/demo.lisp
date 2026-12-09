;;;; crypto-protocol 0.9.1's RSA-ENCRYPT (RSAES-OAEP, RFC 8017) on PEM public
;;;; keys made by the openssl CLI. Every ciphertext is decrypted twice, by
;;;; PyCA cryptography (uv) and by openssl pkeyutl, and compared with the
;;;; plaintext. RUN-DEMOS returns NIL when a check fails.

(in-package #:harness-demos-rsa-oaep)

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())
(defvar *dir* nil "Temp directory with the keys and ciphertexts.")

(defun out (control &rest args) (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun file (name) (merge-pathnames name *dir*))

(defun sh (&rest args)
  "Run ARGS; signal on a non-zero exit. → stdout."
  (multiple-value-bind (code stdout stderr)
      (proc:run args :output :string :error-output :string :timeout 600)
    (unless (zerop code)
      (error "~{~a~^ ~} exited ~d: ~a" args code stderr))
    stdout))

(defun octets (string) (map '(vector (unsigned-byte 8)) #'char-code string))

(defun hex (octets) (format nil "~(~{~2,'0x~}~)" (coerce octets 'list)))

(defun write-octets (octets path)
  (with-open-file (o path :direction :output :element-type '(unsigned-byte 8)
                          :if-exists :supersede)
    (write-sequence octets o))
  path)

(defun first-line (s) (subseq s 0 (position #\Newline s)))

;;; 1 ---------------------------------------------------------------------------

(defvar *keys* '() "(name public-key private-pem-path bits)")

(defun demo-keys ()
  (out "~a~%" (first-line (sh "openssl" "version")))
  (dolist (bits '(2048 3072))
    (let ((priv (namestring (file (format nil "rsa-~d.pem" bits))))
          (pub (namestring (file (format nil "rsa-~d.pub.pem" bits)))))
      (sh "openssl" "genpkey" "-algorithm" "RSA" "-pkeyopt" (format nil "rsa_keygen_bits:~d" bits)
          "-out" priv)
      (sh "openssl" "pkey" "-in" priv "-pubout" "-out" pub)
      (let ((key (crypto:load-public-key (pathname pub))))
        (out "openssl genpkey RSA ~d, pkey -pubout -> (load-public-key #p\"rsa-~d.pub.pem\") => ~s~%"
             bits bits key)
        (check (crypto:key-size key) bits (format nil "key-size ~d" bits))
        (push (list (format nil "rsa-~d" bits) key priv bits) *keys*))))
  (setf *keys* (nreverse *keys*))
  ;; PKCS#1 "BEGIN RSA PUBLIC KEY" PEM, passed as a string.
  (let* ((pkcs1 (sh "openssl" "rsa" "-in" (third (first *keys*)) "-RSAPublicKey_out"))
         (key (crypto:load-public-key pkcs1)))
    (out "openssl rsa -RSAPublicKey_out (~a) as a string => ~s~%" (first-line pkcs1) key)
    (check (crypto:key-size key) 2048 "PKCS#1 key-size")))

;;; 2 ---------------------------------------------------------------------------

(defvar *cases* '() "(label key-name hash label-octets plaintext ciphertext-path)")

(defun add-case (title key-entry hash plaintext &optional (label #()))
  (destructuring-bind (name key priv bits) key-entry
    (declare (ignore priv))
    (let* ((ct (crypto:rsa-encrypt plaintext key :hash hash :label label))
           (path (file (format nil "ct-~d.bin" (length *cases*)))))
      (write-octets ct path)
      (out "  ~38a ~7a ~(~6a~) ~3d octets in -> ~3d out  ~a...~%"
           title name hash (length plaintext) (length ct) (subseq (hex ct) 0 16))
      (check (length ct) (/ bits 8) (format nil "~a: ciphertext length = modulus" title))
      (push (list title name hash label plaintext path) *cases*))))

(defun demo-encrypt ()
  (let ((k2 (first *keys*)) (k3 (second *keys*))
        (password (octets (format nil "s3cret-pass~c" (code-char 0)))))
    (out "(rsa-encrypt plaintext public-key :hash h [:label l]) with no *crypto-backend*~%~
          (built-in SHA-1/256/512; seed from OpenSSL RAND_bytes through cl+ssl):~%~%")
    (add-case "MySQL-style password (NUL-terminated)" k2 :sha1 password)
    (add-case "short text, SHA-256 (default)" k2 :sha256 (octets "hello, OAEP"))
    (add-case "short text, SHA-512" k3 :sha512 (octets "hello, OAEP"))
    (add-case "with a label" k2 :sha256 (octets "labelled") (octets "order-42"))
    (add-case "empty message" k2 :sha256 #())
    ;; k - 2*hLen - 2 octets is the longest OAEP message
    (add-case "longest message, SHA-1 (214 = 256-42)" k2 :sha1
              (make-array 214 :element-type '(unsigned-byte 8) :initial-element 65))
    (add-case "longest message, SHA-256 (190)" k2 :sha256
              (make-array 190 :element-type '(unsigned-byte 8) :initial-element 66))
    (add-case "longest message, 3072/SHA-256 (318)" k3 :sha256
              (make-array 318 :element-type '(unsigned-byte 8) :initial-element 67))
    (setf *cases* (nreverse *cases*))
    (let ((a (crypto:rsa-encrypt (octets "same") (second k2)))
          (b (crypto:rsa-encrypt (octets "same") (second k2))))
      (out "~%Two encryptions of \"same\" differ (random OAEP seed): ~a~%" (not (equalp a b)))
      (check (equalp a b) nil "random seed"))))

;;; 3 ---------------------------------------------------------------------------

(defun demo-python ()
  (let ((manifest (file "manifest.tsv")))
    (with-open-file (m manifest :direction :output :if-exists :supersede)
      (loop for (nil name hash label nil path) in *cases*
            do (assert (string= name "rsa-2048") () "one private key per manifest")
               (format m "~(~a~)~c~a~c~a~%" hash #\Tab
                       (if (plusp (length label)) (hex label) "-") #\Tab (namestring path))))
    (let* ((py (sh "uv" "run" "--no-project" "--with" "cryptography" "python" "-I"
                   (namestring (asdf:system-relative-pathname
                                "harness-demos-rsa-oaep" "crosscheck/rsa_oaep_decrypt.py"))
                   (third (first *keys*)) (namestring manifest)))
           (lines (uiop:split-string (string-right-trim '(#\Newline) py) :separator '(#\Newline))))
      (out "PyCA cryptography ~a, private_key.decrypt(ct, OAEP(MGF1(h), h, label)):~%~%" (first lines))
      (loop for (title nil hash nil plaintext) in *cases*
            for got in (rest lines)
            do (out "  ~38a ~(~6a~) ~a~%" title hash
                    (if (string= got (hex plaintext)) "decrypts to the plaintext" got))
               (check got (hex plaintext) (format nil "python: ~a" title))))))

(defun case-uses (name) (lambda (c) (string= (second c) name)))

;; The 3072-bit case is decrypted by openssl only (one key per Python run).
(defun python-cases () (remove-if-not (case-uses "rsa-2048") *cases*))

;;; 4 ---------------------------------------------------------------------------

(defun demo-openssl ()
  (out "openssl pkeyutl -decrypt -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:h~%~
        -pkeyopt rsa_mgf1_md:h [-pkeyopt rsa_oaep_label:hex]:~%~%")
  (loop for (title name hash label plaintext path) in *cases*
        for priv = (third (find name *keys* :key #'first :test #'string=))
        for md = (string-downcase (symbol-name hash))
        for got = (handler-case
                      (let ((outp (file "pt.bin")))
                        (apply #'sh "openssl" "pkeyutl" "-decrypt" "-inkey" priv
                               "-in" (namestring path) "-out" (namestring outp)
                               "-pkeyopt" "rsa_padding_mode:oaep"
                               "-pkeyopt" (format nil "rsa_oaep_md:~a" md)
                               "-pkeyopt" (format nil "rsa_mgf1_md:~a" md)
                               (when (plusp (length label))
                                 (list "-pkeyopt" (format nil "rsa_oaep_label:~a" (hex label)))))
                        (hex (with-open-file (in outp :element-type '(unsigned-byte 8))
                               (let ((b (make-array (file-length in) :element-type '(unsigned-byte 8))))
                                 (read-sequence b in) b))))
                    (error (c) (format nil "ERROR ~a" c)))
        do (out "  ~38a ~7a ~(~6a~) ~a~%" title name hash
                (if (string= got (hex plaintext)) "decrypts to the plaintext" got))
           (check got (hex plaintext) (format nil "openssl: ~a" title))))

;;; 5 ---------------------------------------------------------------------------

(defmacro outcome (form)
  `(handler-case (progn ,form "no error")
     (error (c) (format nil "~(~a~): ~a" (type-of c) c))))

(defun demo-errors ()
  (let* ((k2 (second (first *keys*)))
         (ec-priv (namestring (file "ec.pem")))
         (ec (progn (sh "openssl" "genpkey" "-algorithm" "EC" "-pkeyopt" "ec_paramgen_curve:P-256"
                        "-out" ec-priv)
                    (crypto:load-public-key (sh "openssl" "pkey" "-in" ec-priv "-pubout")))))
    (flet ((show (title form-text result expected-type)
             (out "  ~a~%    ~a~%    => ~a~%" title form-text result)
             (check (and (search expected-type result) t) t title)))
      (show "191 octets, SHA-256, 2048-bit key (one too many)"
            "(rsa-encrypt (make-array 191 ...) key)"
            (outcome (crypto:rsa-encrypt (make-array 191 :element-type '(unsigned-byte 8)
                                                         :initial-element 0) k2))
            "crypto-error")
      (show "an EC P-256 public key" "(rsa-encrypt #(1 2 3) ec-key)"
            (outcome (crypto:rsa-encrypt (octets "x") ec))
            "crypto-key-error")
      (show "PKCS#1 v1.5 padding" "(rsa-encrypt #(1 2 3) key :padding :pkcs1)"
            (outcome (crypto:rsa-encrypt (octets "x") k2 :padding :pkcs1))
            "crypto-unsupported"))))

(defun run-demos ()
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '()) (*keys* '()) (*cases* '())
        (*print-right-margin* 110)
        (*dir* (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "harness-demos-rsa-oaep-~d/" (random 1000000 (make-random-state t)))
                                 (uiop:temporary-directory)))))
    (ensure-directories-exist *dir*)
    (unwind-protect
         (progn
           (format t "~&crypto-protocol ~a (~a ~a, ~a): RSA-OAEP encryption~%"
                   (asdf:component-version (asdf:find-system "crypto-protocol"))
                   (lisp-implementation-type) (lisp-implementation-version) (software-type))
           (section "1. PEM public keys from the openssl CLI" (demo-keys))
           (section "2. rsa-encrypt: SHA-1, SHA-256, SHA-512, labels, edge lengths" (demo-encrypt))
           (section "3. Decrypted by PyCA cryptography (uv)"
             (let ((*cases* (python-cases))) (demo-python)))
           (section "4. Decrypted by openssl pkeyutl" (demo-openssl))
           (section "5. Errors" (demo-errors)))
      (uiop:delete-directory-tree *dir* :validate t :if-does-not-exist :ignore))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
