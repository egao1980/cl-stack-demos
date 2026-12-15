(in-package #:harness-demos-cl-idna)

(defvar *mismatches* 0)

(defun outcome-codes (outcome)
  "Status codes of an IDNA-ERROR or a quri URI-INVALID-HOST, else NIL."
  (typecase outcome
    (cl-idna:idna-error (cl-idna:idna-error-codes outcome))
    (quri:uri-invalid-host (quri:uri-invalid-host-codes outcome))))

(defun show (label form-text thunk &optional (expect nil expect-p))
  "Print LABEL, the call and its value or condition. EXPECT is a string or a
list of status codes; a different outcome counts as a mismatch."
  (let* ((outcome (handler-case (funcall thunk)
                    (cl-idna:idna-error (c) c)
                    (quri:uri-invalid-host (c) c)))
         (errorp (typep outcome 'condition)))
    (format t "~&  ~@[~a~]~%    ~a~%    => " label form-text)
    (if errorp
        (format t "~a ~s~%       ~a~%" (type-of outcome) (outcome-codes outcome) outcome)
        (format t "~s~%" outcome))
    (when expect-p
      (let ((got (if errorp (outcome-codes outcome) outcome)))
        (unless (equal got expect)
          (incf *mismatches*)
          (format t "    !! expected ~s~%" expect))))))

(defmacro demo (label form &optional (expect nil expect-p))
  `(show ,label ,(let ((*package* (find-package :harness-demos-cl-idna)))
                   (prin1-to-string form))
         (lambda () ,form)
         ,@(when expect-p (list expect))))

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun demo-issue-7 ()
  (section "1. What cl-idna 0.1.0 got wrong (cl-idna#7)")
  (demo "STD3 rules are a check on ASCII now (16.0+ tables have no STD3 statuses)"
        (cl-idna:to-ascii "a_b.com") '(:u1))
  (demo "  ... off on request"
        (cl-idna:to-ascii "a_b.com" :use-std3-ascii-rules-p nil) "a_b.com")
  (demo "Punycode decoding (0.1.0 signalled 'invalid status')"
        (cl-idna:to-unicode "xn--mnchen-3ya.de") "münchen.de")
  (demo "  ... the RFC 3492 decoder itself" (cl-idna:punycode-decode "mnchen-3ya") "münchen")
  (demo "mapping to several code points: U+00BD maps to 1 U+2044 2 (0.1.0 kept the 1)"
        (cl-idna:idna-map "½") "1⁄2")
  (demo "  ... ligature ﬀ maps to ff" (cl-idna:to-ascii "ﬀ.de") "ff.de"))

(defun demo-uts46 ()
  (section "2. UTS #46 processing")
  (demo "mapping + Punycode" (cl-idna:to-ascii "Bücher.DE") "xn--bcher-kva.de")
  (demo "ß kept (Nontransitional, the default)" (cl-idna:to-ascii "faß.de") "xn--fa-hia.de")
  (demo "ẞ to ss (Transitional)" (cl-idna:to-ascii "FAẞ.de" :transitional-processing-p t) "fass.de")
  (demo "ZWNJ between Arabic letters is allowed (CONTEXTJ, Joining_Type from cl-unicode 0.3.2)"
        (cl-idna:to-ascii "نامه‌ای.com") "xn--mgba3gch31f060k.com")
  (demo "  ... and back" (cl-idna:to-unicode "xn--mgba3gch31f060k.com") "نامه‌ای.com")
  (demo "ZWNJ between Latin letters is not (C1)" (cl-idna:to-ascii "a‌b.com") '(:c1))
  (demo "Latin and Hebrew in one label (Bidi rule 5)" (cl-idna:to-ascii "aא.com") '(:b5 :b6))
  (demo "hyphens in positions 3 and 4 (V2)" (cl-idna:to-ascii "ab--cd.example") '(:v2))
  (demo "an A-label that is not Punycode (P4)" (cl-idna:to-unicode "xn--0.pt") '(:p4))
  (demo "an A-label that decodes to ASCII only (P4)" (cl-idna:to-unicode "xn--ASCII-") '(:p4))
  (demo "a 64-letter label (A4_2)" (cl-idna:to-ascii (make-string 64 :initial-element #\a)) '(:a4_2)))

(defun demo-restarts ()
  (section "3. Restarts")
  (format t "~&  CONTINUE: the UTS #46 result with the errors recorded~%")
  (let ((codes nil))
    (let ((result (handler-bind ((cl-idna:idna-error
                                   (lambda (c)
                                     (setf codes (cl-idna:idna-error-codes c))
                                     (continue c))))
                    (cl-idna:to-ascii "ab--cd.a_b.aא"))))
      (format t "    (to-ascii \"ab--cd.a_b.aא\") => ~s, codes ~s~%" result codes)
      (unless (and (equal result "ab--cd.a_b.xn--a-0hc") (equal codes '(:b5 :b6 :u1 :v2)))
        (incf *mismatches*)
        (format t "    !! expected \"ab--cd.a_b.xn--a-0hc\" with (:B5 :B6 :U1 :V2)~%"))))
  (format t "~&  USE-VALUE: a fallback per name~%")
  (dolist (name '("bücher.de" "a_b.com" "xn--0.pt"))
    (format t "    ~s => ~s~%" name
            (handler-bind ((cl-idna:idna-error
                             (lambda (c) (use-value (format nil "<invalid ~(~{~a~^ ~}~)>" (cl-idna:idna-error-codes c)) c))))
              (cl-idna:to-ascii name)))))

(defun demo-quri ()
  (section "4. quri 0.8.0 host encoding: WHATWG URL \"domain to ASCII\" (cl-stack#872)")
  (demo "host of a URL string" (quri:uri-host (quri:uri "http://Bücher.de/a")) "xn--bcher-kva.de")
  (demo "Cyrillic name and TLD" (quri:uri-host (quri:uri "https://пример.рф/")) "xn--e1afmkfd.xn--p1ai")
  (demo "Persian name with ZWNJ" (quri:uri-host (quri:uri "http://نامه‌ای.com/")) "xn--mgba3gch31f060k.com")
  (demo "URL given as UTF-8 octets"
        (quri:uri-host (quri:uri (babel:string-to-octets "http://münchen.de/" :encoding :utf-8)))
        "xn--mnchen-3ya.de")
  (demo "an underscore next to non-ASCII: accepted, as browsers do (UseSTD3ASCIIRules off)"
        (quri:uri-host (quri:uri "http://ab_ü.com/")) "xn--ab_-joa.com")
  (demo "  ... the same name with cl-idna's UTS #46 defaults is U1"
        (cl-idna:to-ascii "ab_ü.com") '(:u1))
  (demo "a leading hyphen (CheckHyphens off)" (quri:uri-host (quri:uri "http://-ü.com/")) "xn----eha.com")
  (demo "a trailing dot (VerifyDnsLength off)" (quri:uri-host (quri:uri "http://ü.com./")) "xn--tda.com.")
  (demo "ZWNJ between Latin letters still fails: URI-INVALID-HOST (C1)"
        (quri:uri-host (quri:uri "http://a‌b.com/")) '(:c1))
  (demo "Latin and Hebrew in one label still fails (Bidi)"
        (quri:uri-host (quri:uri "http://aא.com/")) '(:b5 :b6))
  (demo "a fullwidth % maps to a forbidden domain code point"
        (quri:uri-host (quri:uri "http://ｕ％.com/")) '(:forbidden-domain-code-point))
  (format t "~&  Restarts on URI-INVALID-HOST~%")
  (dolist (restart '(continue use-value))
    (let ((host (handler-bind ((quri:uri-invalid-host
                                 (lambda (c)
                                   (if (eq restart 'continue)
                                       (continue c)
                                       (use-value "invalid.example" c)))))
                  (quri:uri-host (quri:uri "http://a‌b.com/")))))
      (format t "    ~a: http://a‌b.com/ => host ~s~%" restart host)
      (unless (equal host (if (eq restart 'continue) "xn--ab-j1t.com" "invalid.example"))
        (incf *mismatches*)
        (format t "    !! unexpected host~%")))))

(defun run-demos ()
  (let ((*mismatches* 0))
    (format t "cl-idna ~a, cl-unicode ~a, quri ~a~%"
            (asdf:component-version (asdf:find-system "cl-idna"))
            (asdf:component-version (asdf:find-system "cl-unicode"))
            (asdf:component-version (asdf:find-system "quri")))
    (demo-issue-7)
    (demo-uts46)
    (demo-restarts)
    (demo-quri)
    (format t "~&~%~d mismatch~a~%" *mismatches* (if (= *mismatches* 1) "" "es"))
    (zerop *mismatches*)))
