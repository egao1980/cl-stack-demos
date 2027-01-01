(in-package #:harness-demos-unicode-cl-unicode)

;;; Source is ASCII only: non-ASCII text is built from code points.

(defvar *mismatches* 0)

(defun s (&rest code-points)
  (map 'string #'code-char code-points))

(defun cps (string)
  (format nil "~{U+~4,'0X~^ ~}" (map 'list #'char-code string)))

(defun check (label got expect)
  (format t "~&  ~a~%    => ~s~%" label got)
  (unless (equal got expect)
    (incf *mismatches*)
    (format t "    !! expected ~s~%" expect)))

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun demo-new-characters ()
  (section "1. Characters added after Unicode 13.0")
  (loop for (code name script age) in
        '((#x0558 "MODIFIER LETTER ARMENIAN SMALL EH" :armenian (18 0))
          (#x10D40 "GARAY DIGIT ZERO" :garay (16 0))
          (#x1C89 "CYRILLIC CAPITAL LETTER TJE" :cyrillic (16 0))
          (#x1FAE8 "SHAKING FACE" :common (15 0)))
        for char = (code-char code)
        do (check (format nil "U+~4,'0X name / script / cl-unicode:age" code)
                  (list (u:unicode-name char) (u:script char) (cl-unicode:age code))
                  (list name script age)))
  (check "downcase U+1C89 (16.0 case pair)" (cps (u:downcase (s #x1C89))) "U+1C8A"))

(defun demo-emoji ()
  (section "2. Emoji properties (new :emoji capability)")
  (check ":emoji in backend-capabilities"
         (and (member :emoji (u:backend-capabilities (u:default-unicode-backend :emoji))) t) t)
  (loop for (code pict emoji presentation) in
        '((#x1F600 t t t) (#x00A9 t t nil) (#x0023 nil t nil)
          (#x231A t t t) (#x0041 nil nil nil))
        for char = (code-char code)
        do (check (format nil "U+~4,'0X extended-pictographic-p / emoji-p / emoji-presentation-p" code)
                  (list (u:extended-pictographic-p char) (u:emoji-p char)
                        (u:emoji-presentation-p char))
                  (list pict emoji presentation))))

(defun demo-case ()
  (section "3. Full case mapping (SpecialCasing, Final_Sigma) and titlecase")
  ;; Strasse with sharp s, fi ligature, Greek ODOS AS
  (check "upcase Stra<sharp s>e" (u:upcase (s #x53 #x74 #x72 #x61 #xDF #x65)) "STRASSE")
  (check "upcase <fi>sh" (u:upcase (s #xFB01 #x73 #x68)) "FISH")
  (check "downcase Greek ODOS AS: final sigma at word ends"
         (cps (u:downcase (s #x39F #x394 #x39F #x3A3 #x20 #x391 #x3A3)))
         "U+03BF U+03B4 U+03BF U+03C2 U+0020 U+03B1 U+03C2")
  (check "titlecase \"don't stop x-ray\"" (u:titlecase "don't stop x-ray") "Don't Stop X-Ray")
  ;; WB3c keeps the ZWJ emoji sequence one word
  (check "titlecase woman-astronaut ZWJ sequence + \"ok\""
         (cps (u:titlecase (s #x1F469 #x200D #x1F680 #x20 #x6F #x6B)))
         "U+1F469 U+200D U+1F680 U+0020 U+004F U+006B"))

(defun to-ascii-or-relax (name)
  "IDNA ToASCII with STD3 rules; restart RETRY-WITHOUT-STD3 retries without them."
  (restart-case (u:idna-name-to-ascii name :options '(:std3))
    (retry-without-std3 ()
      :report "Retry ToASCII without UseSTD3ASCIIRules."
      (u:idna-name-to-ascii name))))

(defun demo-idna ()
  (section "4. IDNA (UTS #46 for 18.0: STD3 is a validity check)")
  (check "bucher.de with u-umlaut" (u:idna-name-to-ascii (s #x62 #xFC #x63 #x68 #x65 #x72 #x2E #x64 #x65))
         "xn--bcher-kva.de")
  (check "fullwidth AB.com maps to ab.com" (u:idna-name-to-ascii (s #xFF21 #xFF22 #x2E #x63 #x6F #x6D))
         "ab.com")
  (check "a_b.com with default options" (u:idna-name-to-ascii "a_b.com") "a_b.com")
  (check "a_b.com with STD3 rules: UNICODE-IDNA-ERROR"
         (handler-case (u:idna-name-to-ascii "a_b.com" :options '(:std3))
           (u:unicode-idna-error (c)
             (format t "    condition: ~a~%" c)
             (type-of c)))
         'u:unicode-idna-error)
  (check "parenthesized one .com: handler-bind invokes RETRY-WITHOUT-STD3"
         (handler-bind ((u:unicode-idna-error
                          (lambda (c)
                            (format t "    condition: ~a; restart: ~a~%" c
                                    (find-restart 'retry-without-std3 c))
                            (invoke-restart 'retry-without-std3))))
           (to-ascii-or-relax (s #x2474 #x2E #x63 #x6F #x6D)))
         "(1).com"))

(defun ns-per-call (function code-points &optional (rounds 20))
  (let ((start (get-internal-real-time)))
    (dotimes (round rounds)
      (dolist (code-point code-points)
        (funcall function code-point)))
    (round (* 1e9 (/ (- (get-internal-real-time) start) internal-time-units-per-second))
           (* rounds (length code-points)))))

(defun quick-check-or (value c form)
  "CL-UNICODE:QUICK-CHECK; restart USE-VALUE returns VALUE in its place."
  (restart-case (cl-unicode:quick-check c form)
    (use-value (v)
      :report "Return a value in place of the quick check."
      v)))

(defun demo-cl-unicode-030 ()
  (section "5. cl-unicode 0.3.0: derived names, quick check, packed tables")
  (loop for (code name) in
        '((#x9FFF "CJK UNIFIED IDEOGRAPH-9FFF") (#x33479 "CJK UNIFIED IDEOGRAPH-33479")
          (#x17000 "TANGUT IDEOGRAPH-17000") (#x18E00 "JURCHEN CHARACTER-18E00")
          (#x3D000 "SMALL SEAL CHARACTER-3D000"))
        do (check (format nil "U+~4,'0X name, and back with character-named" code)
                  (list (u:unicode-name (code-char code))
                        (cl-unicode:character-named name :want-code-point-p t))
                  (list name code)))
  (check "quick-check U+AC00 (Hangul syllable): NFD / NFC"
         (list (cl-unicode:quick-check #xAC00 :nfd) (cl-unicode:quick-check #xAC00 :nfc))
         '(:no :yes))
  (check "quick-check \"e\" + U+0301 under NFC (composes, so maybe)"
         (cl-unicode:quick-check (s #x65 #x301) :nfc) :maybe)
  (check "quick-check U+0301 U+0327 under NFD (combining classes out of order)"
         (cl-unicode:quick-check (s #x301 #x327) :nfd) :no)
  (check "quick-check with form :nfx: UNICODE-ERROR"
         (handler-case (cl-unicode:quick-check #x41 :nfx)
           (cl-unicode:unicode-error (c)
             (format t "    condition: ~a~%" c)
             :unicode-error))
         :unicode-error)
  (check "same call, handler-bind invokes USE-VALUE :yes"
         (handler-bind ((cl-unicode:unicode-error
                          (lambda (c)
                            (format t "    condition: ~a; restart: ~a~%" c (find-restart 'use-value c))
                            (use-value :yes c))))
           (quick-check-or :yes #x41 :nfx))
         :yes)
  (let ((code-points (loop for i below 20000 collect (mod (* i 7919) #x32000))))
    (format t "~&  ns per call over 20,000 code points (two-stage tables; 0.2.0: ~~140 ns on SBCL)~%")
    (loop for (label function) in (list (list "general-category" #'cl-unicode:general-category)
                                        (list "script" #'cl-unicode:script)
                                        (list "combining-class" #'cl-unicode:combining-class))
          do (format t "    ~a: ~d ns~%" label (ns-per-call function code-points)))))

(defun demo-blank ()
  (section "6. blank-p (UTS #18 POSIX blank: gc=Zs plus TAB)")
  (check "blank-p of SPACE, TAB, NBSP, IDEOGRAPHIC SPACE, LF, A"
         (mapcar (lambda (code) (u:blank-p (code-char code)))
                 '(#x20 #x09 #xA0 #x3000 #x0A #x41))
         '(t t t t nil nil)))

(defun demo-identifiers ()
  (section "7. cl-unicode 0.3.1: XID_Start / XID_Continue as ICU (whole ranges excluded)")
  ;; U+309C semi-voiced sound mark, U+FC63 Arabic ligature (NFKC adds a space), U+FF9F
  (loop for (code xid-start xid-part) in '((#x309C nil nil) (#xFC63 nil nil) (#xFF9F nil t) (#x41 t t))
        do (check (format nil "U+~4,'0X id-start / xid-start-p / xid-part-p" code)
                  (list (u:binary-property-p (code-char code) :id-start)
                        (u:xid-start-p (code-char code))
                        (u:xid-part-p (code-char code)))
                  (list t xid-start xid-part)))
  (check "Default_Ignorable_Code_Point of U+0601, U+FFFA, U+13430, U+200B"
         (mapcar (lambda (code) (u:binary-property-p (code-char code) :default-ignorable-code-point))
                 '(#x601 #xFFFA #x13430 #x200B))
         '(nil nil nil t)))

(defun idna-error-or (thunk)
  "Call THUNK; on UNICODE-IDNA-ERROR print it and return :ERROR."
  (handler-case (funcall thunk)
    (u:unicode-idna-error (c)
      (format t "    condition: ~a~%" c)
      :error)))

(defun demo-idna-conformance ()
  (section "8. IDNA by cl-idna 0.2.0 (IdnaTestV2.txt 18.0.0: 6396 of 6396 lines)")
  (check "xn--mnchen-3ya.de to Unicode" (cps (u:idna-name-to-unicode "xn--mnchen-3ya.de"))
         (cps (s #x6D #xFC #x6E #x63 #x68 #x65 #x6E #x2E #x64 #x65)))
  (check "xn--0 (bad Punycode digit) signals; 0.2.5 accepted it"
         (idna-error-or (lambda () (u:idna-name-to-unicode "xn--0")))
         :error)
  (let ((mixed (s #x5D0 #x61 #x2E #x63 #x6F #x6D)))
    (check "alef + a .com: Bidi rules B2, B3"
           (idna-error-or (lambda () (u:idna-name-to-ascii mixed :options '(:check-bidi))))
           :error)
    (check "same with default options" (u:idna-name-to-ascii mixed)
           "xn--a-zhc.com"))
  (check "a ZWJ b with :check-contextj"
         (idna-error-or (lambda () (u:idna-name-to-ascii (s #x61 #x200D #x62)
                                                         :options '(:check-contextj))))
         :error)
  (let ((long (make-string 64 :initial-element #\a)))
    (check "64-letter label passes by default" (length (u:idna-name-to-ascii long)) 64)
    (check "and fails with :verify-dns-length (A4_2)"
           (idna-error-or (lambda () (u:idna-name-to-ascii long :options '(:verify-dns-length))))
           :error))
  (check "a_b.com: handler-bind invokes CONTINUE, the UTS #46 result"
         (handler-bind ((u:unicode-idna-error
                          (lambda (c)
                            (format t "    restarts: ~a ~a~%"
                                    (find-restart 'continue c) (find-restart 'use-value c))
                            (continue c))))
           (u:idna-name-to-ascii "a_b.com" :options '(:std3)))
         "a_b.com"))

(defun pieces (text kind)
  "TEXT cut at the breaks of KIND; restart USE-WHOLE-TEXT answers it uncut."
  (restart-case
      (let ((pieces nil))
        (u:map-breaks (lambda (start end) (push (subseq text start end) pieces))
                      text :kind kind)
        (nreverse pieces))
    (use-whole-text ()
      :report "Leave the text in one piece."
      (list text))))

(defun demo-breaks ()
  (section "9. Breaks: grapheme clusters and words (0.8.0, UAX #29)")
  (check "kinds of the backend"
         (u:backend-break-kinds (u:default-unicode-backend :breaks)) '(:grapheme :word))
  (flet ((lengths (kind &rest parts)
           ;; PARTS are the expected pieces; the text is all of them together.
           (let ((pieces (pieces (apply #'concatenate 'string parts) kind)))
             (values (mapcar #'cps pieces) (mapcar #'cps parts)))))
    (loop for (label kind . parts)
            in `(("e + combining acute, then x" :grapheme ,(s #x65 #x301) "x")
                 ("family emoji (ZWJ sequence), one cluster" :grapheme
                  ,(s #x1F468 #x200D #x1F469 #x200D #x1F467))
                 ("two flags, a cut between the pairs" :grapheme
                  ,(s #x1F1E9 #x1F1EA) ,(s #x1F1EB #x1F1F7))
                 ("Devanagari conjunct KA VIRAMA SSA" :grapheme ,(s #x915 #x94D #x937))
                 ("words: can't jump 32.3" :word "can't" " " "jump" " " "32.3"))
          do (multiple-value-bind (got expect) (apply #'lengths kind parts)
               (check label got expect))))
  ;; Failure path: line breaks (UAX #14) are not in this backend.
  (check "kind :line: the condition, then restart USE-WHOLE-TEXT"
         (handler-bind ((u:unicode-unsupported
                          (lambda (condition)
                            (format t "  ~a~%" condition)
                            (invoke-restart 'use-whole-text))))
           (pieces "one two" :line))
         '("one two")))

(defun run-demos ()
  (setf *mismatches* 0)
  (format t "unicode-backend-cl-unicode ~a, cl-unicode ~a, unicode-protocol ~a~%"
          (version-of "unicode-backend-cl-unicode") (version-of "cl-unicode")
          (version-of "unicode-protocol"))
  (demo-new-characters)
  (demo-emoji)
  (demo-case)
  (demo-idna)
  (demo-cl-unicode-030)
  (demo-blank)
  (demo-identifiers)
  (demo-idna-conformance)
  (demo-breaks)
  (format t "~&~%mismatches: ~D~%" *mismatches*)
  (zerop *mismatches*))
