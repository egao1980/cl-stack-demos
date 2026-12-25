(in-package #:harness-demos-icu-calls)

(defvar *mismatches* 0)

(defun show (label value expect)
  "Print LABEL, VALUE and whether it is EXPECT (EQUAL)."
  (let ((ok (equal value expect)))
    (unless ok (incf *mismatches*))
    (format t "~&  ~A~%    => ~S~:[   MISMATCH, expected ~S~;~]~%" label value ok expect)))

(defun section (title)
  (format t "~&~%== ~A ==~%" title))

(defun isolated (before name after)
  "MF2 wraps a placeholder in FSI ... PDI."
  (format nil "~A~C~A~C~A" before (code-char #x2068) name (code-char #x2069) after))

;;; 1. MF2 with non-ASCII patterns and arguments (cl-stack-icu#24).

(defun demo-mf2 ()
  (section "MF2 messages, non-ASCII (79.1.3 cut these short)")
  (show "(mf2-format-message \"Hello {$name}!\" '((\"name\" . \"Žofie Dvořák\")))"
        (cl-stack-icu:mf2-format-message "Hello {$name}!" '(("name" . "Žofie Dvořák")))
        (isolated "Hello " "Žofie Dvořák" "!"))
  (show "(mf2-format-message \"Příliš žluťoučký {$animal}!\" '((\"animal\" . \"kůň\")))"
        (cl-stack-icu:mf2-format-message "Příliš žluťoučký {$animal}!"
                                         '(("animal" . "kůň")))
        (isolated "Příliš žluťoučký " "kůň" "!")))

;;; 2. The call helpers (cl-stack-icu#25) on locale case mapping.

(defun change-case (string locale direction)
  "STRING through u_strToUpper / u_strToLower in LOCALE: with-uchars for the
input, call-with-uchar-output for the size-then-fill output."
  (cl-stack-icu:with-uchars (src length string)
    (cl-stack-icu:call-with-uchar-output
     (lambda (dest capacity err)
       (ecase direction
         (:upper (cl-stack-icu:u-str-to-upper dest capacity src length locale err))
         (:lower (cl-stack-icu:u-str-to-lower dest capacity src length locale err))))
     "u-str-to-case")))

(defun demo-helpers ()
  (section "with-uchars + call-with-uchar-output: locale case mapping")
  (show "(change-case \"istanbul\" \"en\" :upper)" (change-case "istanbul" "en" :upper) "ISTANBUL")
  (show "(change-case \"istanbul\" \"tr\" :upper)" (change-case "istanbul" "tr" :upper) "İSTANBUL")
  (show "(change-case \"DIYARBAKIR\" \"tr\" :lower)" (change-case "DIYARBAKIR" "tr" :lower) "dıyarbakır")
  (show "(change-case \"straße\" \"de\" :upper)  ; output longer than input"
        (change-case "straße" "de" :upper) "STRASSE")
  (show "(change-case (string (code-char #x10428)) \"en\" :upper)  ; Deseret, two UChars"
        (change-case (string (code-char #x10428)) "en" :upper) (string (code-char #x10400))))

;;; 3. A failure: ICU-ERROR names the call; the caller's USE-VALUE restart picks a fallback.

(defun lower-or-fallback (thunk fallback)
  "Call THUNK with a USE-VALUE restart; an ICU-ERROR picks FALLBACK through it."
  (handler-bind ((cl-stack-icu:icu-error
                   (lambda (c)
                     (format t "~&    signalled: ~A~%" c)
                     (use-value fallback c))))
    (restart-case (funcall thunk)
      (use-value (value) value))))

(defun demo-failure ()
  (section "with-icu-error / call-with-uchar-output: a failure as ICU-ERROR")
  (show "(with-icu-error (err \"ucol-open\") (ucol-open \"cs\" err))  ; success: the collator"
        (let ((coll (cl-stack-icu:with-icu-error (err "ucol-open")
                      (cl-stack-icu:ucol-open "cs" err))))
          (prog1 (not (cffi:null-pointer-p coll))
            (cl-stack-icu:ucol-close coll)))
        t)
  (show "NULL source with length 5 to u_strToLower, USE-VALUE \"?\""
        (lower-or-fallback
         (lambda ()
           (cl-stack-icu:call-with-uchar-output
            (lambda (dest capacity err)
              (cl-stack-icu:u-str-to-lower dest capacity (cffi:null-pointer) 5 "" err))
            "u-str-to-lower"))
         "?")
        "?")
  (show "MF2 syntax error, USE-VALUE \"(no message)\""
        (lower-or-fallback
         (lambda () (cl-stack-icu:mf2-format-message "Hello {$name" '(("name" . "Ada"))))
         "(no message)")
        "(no message)"))

;;; 4. UIDNAInfo.errors named by the uidna-error cenum (cl-stack-icu#19).

(defun uidna-errors (bits)
  "Keywords of the uidna-error bits set in BITS, in bit order."
  (sort (loop for key in (cffi:foreign-enum-keyword-list 'cl-stack-icu:uidna-error)
              when (logtest bits (cffi:foreign-enum-value 'cl-stack-icu:uidna-error key))
                collect key)
        #'< :key (lambda (key) (cffi:foreign-enum-value 'cl-stack-icu:uidna-error key))))

(defun name-to-ascii (name)
  "UTS #46 ToASCII of NAME by ICU: (values ascii error-keywords). UIDNAInfo is
16 bytes: int16 size, two flag bytes, uint32 errors, two reserved int32."
  (let ((idna (cl-stack-icu:with-icu-error (err "uidna-open-uts46")
                (cl-stack-icu:uidna-open-uts46
                 (logior cl-stack-icu:+uidna-check-bidi+
                         cl-stack-icu:+uidna-check-contextj+
                         cl-stack-icu:+uidna-nontransitional-to-ascii+)
                 err))))
    (unwind-protect
         (cffi:with-foreign-pointer (info 16)
           (let ((ascii
                   (cl-stack-icu:with-uchars (src length name)
                     (cl-stack-icu:call-with-uchar-output
                      (lambda (dest capacity err)
                        (dotimes (i 16) (setf (cffi:mem-aref info :uint8 i) 0))
                        (setf (cffi:mem-ref info :int16) 16)
                        (cl-stack-icu:uidna-name-to-ascii idna src length dest capacity info err))
                      "uidna-name-to-ascii"))))
             (values ascii (uidna-errors (cffi:mem-ref info :uint32 4)))))
      (cl-stack-icu:uidna-close idna))))

(defun demo-uidna ()
  (section "UIDNAInfo.errors decoded with the uidna-error cenum")
  (show "(foreign-enum-value 'uidna-error :disallowed)"
        (cffi:foreign-enum-value 'cl-stack-icu:uidna-error :disallowed) #x80)
  (show "(name-to-ascii \"Bücher.example\")"
        (multiple-value-list (name-to-ascii "Bücher.example"))
        '("xn--bcher-kva.example" nil))
  (show "(name-to-ascii \"-ab-.example\")"
        (second (multiple-value-list (name-to-ascii "-ab-.example")))
        '(:leading-hyphen :trailing-hyphen))
  (show "(name-to-ascii \"xn--ab.example\")  ; an A-label ICU rejects"
        (second (multiple-value-list (name-to-ascii "xn--ab.example")))
        '(:invalid-ace-label))
  (show "(name-to-ascii \"a\\u200Db.example\")  ; ZWJ outside a virama"
        (second (multiple-value-list
                 (name-to-ascii (format nil "a~Cb.example" (code-char #x200D)))))
        '(:contextj)))

(defun run-demos ()
  (setf *mismatches* 0)
  (format t "cl-stack-icu ~A, ICU ~A~%"
          (asdf:component-version (asdf:find-system "cl-stack-icu"))
          (cl-stack-icu:icu-version-string))
  (demo-mf2)
  (demo-helpers)
  (demo-failure)
  (demo-uidna)
  (format t "~&~%mismatches: ~D~%" *mismatches*)
  *mismatches*)
