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
         (and (member :emoji (u:backend-capabilities u:*unicode-backend*)) t) t)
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
  (restart-case (u:idna-name-to-ascii name)
    (retry-without-std3 ()
      :report "Retry ToASCII without UseSTD3ASCIIRules."
      (u:idna-name-to-ascii name :options '(:no-std3)))))

(defun demo-idna ()
  (section "4. IDNA (UTS #46 for 18.0: STD3 is a validity check)")
  (check "bucher.de with u-umlaut" (u:idna-name-to-ascii (s #x62 #xFC #x63 #x68 #x65 #x72 #x2E #x64 #x65))
         "xn--bcher-kva.de")
  (check "fullwidth AB.com maps to ab.com" (u:idna-name-to-ascii (s #xFF21 #xFF22 #x2E #x63 #x6F #x6D))
         "ab.com")
  (check "a_b.com with STD3 rules: UNICODE-IDNA-ERROR"
         (handler-case (u:idna-name-to-ascii "a_b.com")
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

(defun run-demos ()
  (setf *mismatches* 0)
  (format t "unicode-backend-cl-unicode ~a, cl-unicode ~a, unicode-protocol ~a~%"
          (version-of "unicode-backend-cl-unicode") (version-of "cl-unicode")
          (version-of "unicode-protocol"))
  (demo-new-characters)
  (demo-emoji)
  (demo-case)
  (demo-idna)
  (format t "~&~%mismatches: ~D~%" *mismatches*)
  (zerop *mismatches*))
