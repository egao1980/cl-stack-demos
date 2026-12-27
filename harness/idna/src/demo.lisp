(in-package #:harness-demos-idna)

(defvar *mismatches* 0)

(defun show (label form-text thunk &optional (expect nil expect-p))
  "Print LABEL, the call and its value or IDNA-ERROR. EXPECT is a string or an
error code keyword; a different outcome counts as a mismatch."
  (let ((outcome (handler-case (funcall thunk)
                   (stack-idna:idna-error (c) c))))
    (format t "~&  ~@[~a~]~%    ~a~%    => " label form-text)
    (if (typep outcome 'stack-idna:idna-error)
        (format t "IDNA-ERROR ~s: ~a~%" (stack-idna:idna-error-code outcome) outcome)
        (format t "~s~%" outcome))
    (when expect-p
      (let ((got (if (typep outcome 'stack-idna:idna-error)
                     (stack-idna:idna-error-code outcome)
                     outcome)))
        (unless (equal got expect)
          (incf *mismatches*)
          (format t "    !! expected ~s~%" expect))))))

(defmacro demo (label form &optional (expect nil expect-p))
  `(show ,label ,(let ((*package* (find-package :harness-demos-idna)))
                   (prin1-to-string form))
         (lambda () ,form)
         ,@(when expect-p (list expect))))

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun demo-basics ()
  (section "1. ToASCII and ToUnicode")
  (demo "mapping + Punycode" (stack-idna:to-ascii "Bücher.DE") "xn--bcher-kva.de")
  (demo "back" (stack-idna:to-unicode "xn--bcher-kva.de") "bücher.de")
  (demo "ß kept (Nontransitional, the default)" (stack-idna:to-ascii "faß.de") "xn--fa-hia.de")
  (demo "ß mapped to ss (Transitional)"
        (stack-idna:to-ascii "faß.de" :transitional-processing-p t) "fass.de")
  (demo "ideographic full stop is a label separator" (stack-idna:to-ascii "例。测试")
        "xn--fsq.xn--0zwm56d")
  (demo "root label kept" (stack-idna:to-ascii "example.com.") "example.com."))

(defun demo-checks ()
  (section "2. Validity checks (cl-stack-idna 0.1.0 passed or wrongly rejected these)")
  (demo "hyphens elsewhere are fine" (stack-idna:to-ascii "a--b.com") "a--b.com")
  (demo "V2: hyphens in positions 3 and 4" (stack-idna:to-ascii "ab--cd.example") :v2)
  (demo "  ... unless CheckHyphens is off"
        (stack-idna:to-ascii "ab--cd.example" :check-hyphens-p nil) "ab--cd.example")
  (demo "A4_2: a 64-letter label"
        (stack-idna:to-ascii (make-string 64 :initial-element #\a)) :a4-2)
  (demo "A4_1: a 255-character name"
        (stack-idna:to-ascii (format nil "~{~a~^.~}" (make-list 4 :initial-element (make-string 63 :initial-element #\x))))
        :a4-1)
  (demo "A3: an A-label that is not Punycode" (stack-idna:to-ascii "xn---9uc") :a3)
  (demo "V6: an A-label hiding a disallowed code point (U+00A0 inside)"
        (stack-idna:to-unicode "xn--a-4ba") :v6)
  (demo "B1: a domain with Hebrew, whose other label starts with a digit"
        (stack-idna:to-ascii "0a.א") :b1)
  (demo "B5: Latin and Hebrew in one label" (stack-idna:to-ascii "aא") :b5)
  (demo "C2: ZERO WIDTH JOINER not after a virama" (stack-idna:to-ascii "क‍ष") :c2)
  (demo "  ... after a virama it stays" (stack-idna:to-ascii "क्‍ष") "xn--11b2ezcw70k")
  (demo "CONTEXTO is off by default, like ICU" (stack-idna:to-ascii "a·l") "xn--al-0ea")
  (demo "  ... :check-contexto-p t: MIDDLE DOT must sit between two l"
        (stack-idna:to-ascii "a·l" :check-contexto-p t) :contexto)
  (demo "  ... l·l is the Catalan case it allows"
        (stack-idna:to-ascii "l·l" :check-contexto-p t) "xn--ll-0ea")
  (demo "  ... KATAKANA MIDDLE DOT needs kana or Han in the label"
        (stack-idna:to-ascii "・" :check-contexto-p t) :contexto))

(defun demo-restarts ()
  (section "3. Restarts")
  (format t "~&  CONTINUE on every error: keep going and collect the codes, as ICU's error flags do~%")
  (let ((errors '()))
    (let ((result (handler-bind ((stack-idna:idna-error
                                   (lambda (c)
                                     (push (list (stack-idna:idna-error-code c)
                                                 (stack-idna:idna-error-label c))
                                           errors)
                                     (continue c))))
                    (stack-idna:to-ascii "ab--cd.क‍ष.0a.א"))))
      (format t "    (to-ascii \"ab--cd.क‍ष.0a.א\") => ~s~%" result)
      (format t "    errors: ~s~%" (reverse errors))
      (unless (equal (mapcar #'first (reverse errors)) '(:v2 :c2 :b1))
        (incf *mismatches*)
        (format t "    !! expected codes (:V2 :C2 :B1)~%"))))
  (format t "~&  USE-VALUE: return a fallback for a name that fails~%")
  (dolist (name '("bücher.de" "ab--cd.example" "xn---9uc"))
    (format t "    ~s => ~s~%" name
            (handler-bind ((stack-idna:idna-error
                             (lambda (c) (use-value (format nil "<invalid ~(~a~)>" (stack-idna:idna-error-code c)) c))))
              (stack-idna:to-ascii name))))
  (format t "~&  The restarts offered with the condition:~%")
  (handler-bind ((stack-idna:idna-error
                   (lambda (c)
                     (let ((seen '()))
                       ;; innermost restart of each name: the ones cl-stack-idna establishes
                       (dolist (r (compute-restarts c))
                         (when (and (member (restart-name r) '(continue use-value))
                                    (not (member (restart-name r) seen)))
                           (push (restart-name r) seen)
                           (format t "    ~a: ~a~%" (restart-name r) r))))
                     (use-value nil c))))
    (stack-idna:to-ascii "-bad-")))

(defun demo-idna2008 ()
  (section "4. Strict IDNA2008, and ZERO WIDTH NON-JOINER by Joining_Type (0.5.0)")
  (demo "UTS #46 alone lets symbols through, like ICU" (stack-idna:to-ascii "☃.net") "xn--n3h.net")
  (demo "  ... :check-idna2008-p t: RFC 5892 does not allow U+2603"
        (stack-idna:to-ascii "☃.net" :check-idna2008-p t) :idna2008)
  (demo "  ... letters stay fine" (stack-idna:to-ascii "faß.de" :check-idna2008-p t) "xn--fa-hia.de")
  (demo "  ... and it implies the CONTEXTO rules" (stack-idna:to-ascii "a·l" :check-idna2008-p t) :contexto)
  (demo "the categories behind it, for a ☃ · and ZWNJ"
        (mapcar #'stack-idna:idna2008-category '(#x61 #x2603 #xB7 #x200C))
        '(:pvalid :disallowed :contexto :contextj))
  (demo "a Persian name with a ZWNJ between two letters that join (0.4.0 refused it)"
        (stack-idna:to-ascii (format nil "نامه~cای.com" (code-char #x200C)))
        "xn--mgba3gch31f060k.com")
  (demo "  ... between letters that do not join it stays an error"
        (stack-idna:to-ascii (format nil "a~cb.com" (code-char #x200C))) :c1))

(defun run-demos ()
  (let ((*mismatches* 0))
    (format t "cl-stack-idna ~a~%" (asdf:component-version (asdf:find-system "cl-stack-idna")))
    (demo-basics)
    (demo-checks)
    (demo-restarts)
    (demo-idna2008)
    (format t "~&~%~d mismatch~a~%" *mismatches* (if (= *mismatches* 1) "" "es"))
    (zerop *mismatches*)))
