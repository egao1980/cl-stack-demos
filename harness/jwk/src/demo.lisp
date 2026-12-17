;;;; crypto-protocol 0.11.0's JWK-PUBLIC-KEY. A JWKS (RFC 7517 A.1 keys, the
;;;; RFC 7515 A.2 / A.3 and RFC 8037 A.2 keys, an HMAC key and two broken EC
;;;; keys) is read with json-protocol; each key is imported or skipped
;;;; through a SKIP-KEY restart. Then the RFCs' JWS examples are verified with
;;;; the imported keys on crypto-backend-ironclad. RUN-DEMOS returns NIL when a
;;;; check fails.

(in-package #:harness-demos-jwk)

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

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

(defun fixture (name)
  (asdf:system-relative-pathname "harness-demos-jwk" (concatenate 'string "fixtures/" name)))

(defun read-text (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((s (make-string (file-length in))))
      (subseq s 0 (read-sequence s in)))))

(defun b64url (text) (enc:decode text :encoding :base64url))
(defun ascii (text) (enc:encode text :encoding :utf-8))
(defun hex (octets) (format nil "~(~{~2,'0x~}~)" (coerce octets 'list)))

(defun key-summary (key)
  (let ((c (crypto:key-components key)))
    (case (crypto:key-algorithm key)
      (:rsa (format nil "RSA ~d bits, e=~d" (integer-length (getf c :n)) (getf c :e)))
      (:ec (format nil "EC ~a, point ~d octets" (getf c :curve) (length (getf c :point))))
      (t (format nil "~a, ~d octets" (crypto:key-algorithm key) (length (getf c :public)))))))

;;; ---------------------------------------------------------------------------
;;; 1. JWKS import with a SKIP-KEY restart

(defun import-jwks (jwks)
  "Alist (kid . public-key) of the keys of JWKS that import. Each key runs under
a SKIP-KEY restart, so a handler decides what to do with a key that does not."
  (loop for jwk across (coerce (gethash "keys" jwks) 'vector)
        for kid = (gethash "kid" jwk)
        for key = (restart-case (crypto:jwk-public-key jwk)
                    (skip-key ()
                      :report "Skip this JWK."
                      nil))
        when key collect (cons kid key)))

(defvar *skipped* '())

(defun demo-import ()
  (let* ((jwks (json:decode (read-text (fixture "jwks.json"))))
         (keys (handler-bind
                   ((crypto:crypto-jwk-error
                      (lambda (c)
                        (push (list (type-of c) (crypto:crypto-jwk-error-member c)
                                    (princ-to-string c))
                              *skipped*)
                        (out "  skip: ~a~%        (~(~a~), member ~s)~%" c (type-of c)
                             (crypto:crypto-jwk-error-member c))
                        (invoke-restart 'skip-key))))
                 (import-jwks jwks))))
    (out "~%  imported ~d of ~d keys:~%" (length keys) (length (gethash "keys" jwks)))
    (loop for (kid . key) in keys
          do (out "  ~20a ~a~%      SPKI SHA-256 ~a~%" kid (key-summary key)
                  (subseq (hex (crypto:digest (crypto:key-der key))) 0 32)))
    (check (mapcar #'car keys)
           '("rfc7517-a1-ec" "rfc7517-a1-rsa" "rfc7515-a2" "rfc7515-a3" "rfc8037-a2")
           "imported kids")
    (check (mapcar #'first (reverse *skipped*))
           '(crypto:crypto-jwk-unsupported crypto:crypto-jwk-error crypto:crypto-jwk-error)
           "skipped: oct, short x, off-curve")
    (check (mapcar #'second (reverse *skipped*)) '("kty" "x" nil) "members at fault")
    (check (typep (make-condition 'crypto:crypto-jwk-unsupported) 'crypto:crypto-unsupported)
           t "crypto-jwk-unsupported is a crypto-unsupported")
    (check (notany (lambda (s) (search "GawgguFyGrWKav7AX4VKUg" (third s))) *skipped*)
           t "the HMAC secret is not in any report")
    keys))

;;; ---------------------------------------------------------------------------
;;; 2. JWS signatures from the RFCs, verified with the imported keys

(defparameter +jws-algorithms+
  '(("RS256" . :rsa-pkcs1-sha256) ("ES256" . :ecdsa-p256-sha256) ("EdDSA" . :ed25519)))

(defun verify-jws (compact key alg)
  "T when the compact JWS verifies under KEY; CRYPTO-AUTHENTICATION-ERROR if not."
  (let* ((dot2 (position #\. compact :from-end t))
         (input (ascii (subseq compact 0 dot2)))
         (signature (b64url (subseq compact (1+ dot2)))))
    (crypto:verify input signature :key key :algorithm (cdr (assoc alg +jws-algorithms+ :test #'string=)))))

(defun demo-verify (keys)
  (with-open-file (in (fixture "jws.txt"))
    (loop for line = (read-line in nil)
          while line
          do (destructuring-bind (kid alg compact) (uiop:split-string line :separator '(#\Space))
               (let* ((key (cdr (assoc kid keys :test #'string=)))
                      (payload (subseq compact (1+ (position #\. compact))
                                       (position #\. compact :from-end t))))
                 (out "~%  ~a (~a), key ~a~%    payload ~s~%" kid alg kid
                      (enc:decode (b64url payload) :encoding :utf-8))
                 (check (verify-jws compact key alg) t (format nil "~a verifies" kid))
                 (out "    signature verifies~%")
                 ;; one changed payload octet: refused
                 (let* ((bad (copy-seq compact))
                        (i (+ (position #\. bad) 2)))
                   (setf (char bad i) (if (char= (char bad i) #\A) #\B #\A))
                   (check (handler-case (verify-jws bad key alg)
                            (crypto:crypto-authentication-error (c)
                              (out "    tampered payload: ~a~%" c)
                              :refused))
                          :refused (format nil "~a tampered" kid))))))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '() *skipped* '())
  (let ((keys nil))
    (out "crypto-protocol ~a, crypto-backend-ironclad ~a, json-protocol ~a, cl-stack-oauth2 ~a~%"
         (asdf:component-version (asdf:find-system "crypto-protocol"))
         (asdf:component-version (asdf:find-system "crypto-backend-ironclad"))
         (asdf:component-version (asdf:find-system "json-protocol"))
         (asdf:component-version (asdf:find-system "cl-stack-oauth2")))
    (section "1. A JWKS read with json-protocol, keys imported or skipped (SKIP-KEY restart)"
      (setf keys (demo-import)))
    (section "2. RFC 7515 A.2 (RS256), A.3 (ES256), RFC 8037 A.4 (EdDSA) with the imported keys"
      (demo-verify keys))
    (section "3. cl-stack-oauth2: ID tokens against a JWKS from a loopback endpoint"
      (funcall 'demo-oidc))
    (section "4. JWKS endpoint down (USE-CACHED-KEYS restart), size cap, plain http"
      (funcall 'demo-oidc-outage))
    (banner "Summary")
    (out "~d checks, ~d mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (and (zerop *mismatches*) (null *failed-sections*))))
