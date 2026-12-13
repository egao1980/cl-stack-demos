(in-package #:harness-demos-mail-addr-spec)

(defvar *mismatches* 0)

(defun check (ok what)
  (unless ok
    (incf *mismatches*)
    (format t "    !! expected ~a~%" what)))

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun reading (address)
  "What PARSE-ADDRESS (smtplib's reading) makes of ADDRESS."
  (handler-case (multiple-value-bind (spec name) (mail:parse-address address)
                  (format nil "~s~@[ name ~s~]" spec name))
    (mail:mail-address-error () "refused")))

(defun verdict (address idn)
  (if (mail:valid-addr-spec-p address :idn idn) "valid" "invalid"))

(defparameter *issue-rows*
  ;; address, JSON Schema format, valid? (mail-protocol#25, JSON-Schema-Test-Suite e2a68a15)
  '(("\"\\a\"@iana.org" :email t)
    ("test@[RFC-5322-domain-literal]" :email nil)
    ("a@[]" :email nil)
    ("a@[1.2.3]" :email nil)
    ("a@[1.2.3.4.5]" :email nil)
    ("joe.bloggs@[127.0.0.300]" :email nil)
    ("test@-iana.org" :email nil)
    ("test@iana-.com" :email nil)
    ("joe.bloggs@invalid=domain.com" :email nil)
    ("2962" :email nil)
    ("user＠example.com" :idn-email nil)
    ("δοκιμή@-example.com" :idn-email nil)
    ("δοκιμή@example-.com" :idn-email nil)))

(defun demo-reading-against-checking ()
  (section "1. Reading a header (parse-address) against checking one mailbox (valid-addr-spec-p)")
  (format t "  The rows of mail-protocol#25: parse-address reads them as smtplib does;~%")
  (format t "  the strict check gives the JSON-Schema-Test-Suite verdict.~%")
  (loop for (address format expected) in *issue-rows*
        for idn = (eq format :idn-email)
        do (format t "  ~32a ~10a parse-address: ~28a strict: ~a~%"
                   (prin1-to-string address) (string-downcase format) (reading address) (verdict address idn))
           (check (eq expected (mail:valid-addr-spec-p address :idn idn))
                  (if expected "valid" "invalid"))))

(defun show-parts (address &rest args)
  (multiple-value-bind (local domain) (apply #'mail:parse-addr-spec address args)
    (format t "  ~s~@[ ~s~]~%    local ~s  domain ~s~%" address args local domain)
    (list local domain)))

(defun demo-parts ()
  (section "2. parse-addr-spec: local part and domain, as written")
  (check (equal '("\"joe bloggs\"" "example.com") (show-parts "\"joe bloggs\"@example.com"))
         "a quoted local part")
  (check (equal '("joe" "[IPv6:2001:db8::1]") (show-parts "joe@[IPv6:2001:db8::1]"))
         "an IPv6 address literal")
  (check (equal '("joe" "[192.0.2.1]") (show-parts "joe@[192.0.2.1]"))
         "an IPv4 address literal")
  (check (equal '("실례" "실례.테스트") (show-parts "실례@실례.테스트"))
         "an internationalized mailbox (RFC 6531, the default)")
  (format t "  the same mailbox with :idn nil (JSON Schema \"email\"): ~a~%"
          (verdict "실례@실례.테스트" nil))
  (check (not (mail:valid-addr-spec-p "실례@실례.테스트" :idn nil)) "invalid")
  (format t "  limits: 64-octet local part ~a, 65 ~a; 32 x \"é\" (64 octets) ~a, + \"a\" ~a~%"
          (verdict (format nil "~a@example.com" (make-string 64 :initial-element #\a)) nil)
          (verdict (format nil "~a@example.com" (make-string 65 :initial-element #\a)) nil)
          (verdict (format nil "~a@example.com" (make-string 32 :initial-element #\LATIN_SMALL_LETTER_E_WITH_ACUTE)) t)
          (verdict (format nil "~aa@example.com" (make-string 32 :initial-element #\LATIN_SMALL_LETTER_E_WITH_ACUTE)) t))
  (check (not (mail:valid-addr-spec-p (format nil "~aa@example.com" (make-string 32 :initial-element #\LATIN_SMALL_LETTER_E_WITH_ACUTE))))
         "65 octets refused"))

(defun describe-failure (address)
  (handler-case (progn (mail:parse-addr-spec address) (format t "  ~s: valid~%" address) nil)
    (mail:mail-address-error (c)
      (let ((cause (mail:mail-address-error-cause c)))
        (format t "  ~s~%    ~a: ~a~%    cause: ~a~@[ (code ~s)~]~%"
                address (type-of c) c (if cause (type-of cause) "none")
                (and (typep cause 'cl-stack-idna:idna-error) (cl-stack-idna:idna-error-code cause)))
        cause))))

(defun demo-conditions ()
  (section "3. Failures: MAIL-ADDRESS-ERROR, its cause, and the USE-VALUE restart")
  (check (eq :v3 (cl-stack-idna:idna-error-code (describe-failure "ann@-ex.example")))
         "an IDNA-ERROR with code :V3")
  (check (eq :v2 (cl-stack-idna:idna-error-code (describe-failure "ann@ab--cd.example")))
         "an IDNA-ERROR with code :V2")
  (check (typep (describe-failure "ann@[127.0.0.300]") 'ip-protocol:ip-parse-error)
         "an IP-PARSE-ERROR")
  (check (null (describe-failure "Ann <ann@ex.example>")) "no cause")
  (format t "~&  USE-VALUE from a handler: a sign-up form falls back to the address on file~%")
  (let ((fixed (handler-bind ((mail:mail-address-error
                                (lambda (c)
                                  (format t "    refused ~s (~a); using the address on file~%"
                                          (mail:mail-address-error-address c) (mail:mail-error-message c))
                                  (use-value "ann@ex.example" c))))
                 (multiple-value-list (mail:parse-addr-spec "ann@ex．example")))))
    (format t "    => ~s~%" fixed)
    (check (equal fixed '("ann" "ex.example")) "(\"ann\" \"ex.example\")")))

(defun run-demos ()
  (let ((*mismatches* 0))
    (format t "mail-protocol ~a, cl-stack-idna ~a, ip-protocol ~a~%"
            (asdf:component-version (asdf:find-system "mail-protocol"))
            (asdf:component-version (asdf:find-system "cl-stack-idna"))
            (asdf:component-version (asdf:find-system "ip-protocol")))
    (demo-reading-against-checking)
    (demo-parts)
    (demo-conditions)
    (format t "~&~%~d mismatch~a~%" *mismatches* (if (= *mismatches* 1) "" "es"))
    (zerop *mismatches*)))
