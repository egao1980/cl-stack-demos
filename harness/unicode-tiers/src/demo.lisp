(in-package #:harness-demos-unicode-tiers)

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun name-of (backend)
  (string-downcase (symbol-name (class-name (class-of backend)))))

(defun answer (thunk)
  "THUNK's value, or the condition it signalled, printed short."
  (handler-case (let ((v (funcall thunk)))
                  (if (stringp v) (format nil "~s" v) (format nil "~(~s~)" v)))
    (u:unicode-error (c)
      (format nil "~(~a~): ~a" (type-of c) c))))

(defun demo-choice ()
  (section "1. Which backend this Lisp gets, and why")
  (format t "  Lisp: ~a ~a on ~a~%" (lisp-implementation-type) (lisp-implementation-version)
          (software-type))
  (format t "  Tier order (unicode-protocol): ~(~s~)~%" u:*unicode-backend-tier-order*)
  (format t "  Registered, best first:~%")
  (dolist (b (u:unicode-backends))
    (format t "    ~20a tier ~(~11s~) available ~:[no~;yes~]~%      capabilities: ~{~(~a~)~^ ~}~%"
            (name-of b) (u:backend-tier b) (u:backend-available-p b)
            (u:backend-capabilities b)))
  (format t "  *unicode-backend*: ~s (nothing set explicitly)~%" u:*unicode-backend*)
  (dolist (capability '(nil :properties :casefold :idna :breaks))
    (format t "  default for ~(~12s~) => ~a~%" (or capability :any)
            (name-of (u:default-unicode-backend capability)))))

(defparameter *questions*
  `(("casefold \"Straße\"" . ,(lambda () (u:casefold "Straße")))
    ("simple-casefold of ß (no S fold: stays U+00DF)"
     . ,(lambda () (format nil "U+~4,'0X" (u:simple-casefold #xDF))))
    ("Word_Break of '" . ,(lambda () (u:int-property #\' :word-break)))
    ("East_Asian_Width of あ (W in EastAsianWidth.txt)"
     . ,(lambda () (u:east-asian-width (code-char #x3042))))
    ("idna-map \"ΑΒΓ.ＣＯＭ\"" . ,(lambda () (u:idna-map "ΑΒΓ.ＣＯＭ")))
    ("idna-map E + U+0301 (no NFC in the Map step)"
     . ,(lambda () (map 'list (lambda (c) (format nil "U+~4,'0X" (char-code c)))
                        (u:idna-map (format nil "E~c" (code-char #x301))))))
    ("idna-name-to-ascii \"bücher.de\"" . ,(lambda () (u:idna-name-to-ascii "bücher.de")))))

(defun demo-tiers ()
  (section "2. The same questions, each tier on its own (:backend)")
  (dolist (b (u:unicode-backends))
    (when (u:backend-available-p b)
      (format t "  ~a (~(~s~))~%" (name-of b) (u:backend-tier b))
      (loop for (label . thunk) in *questions*
            do (format t "    ~45a => ~a~%" label
                       (answer (lambda () (u:with-unicode-backend b (funcall thunk)))))))))

(defun demo-preference ()
  (section "3. A preference overrides the tiers, for a while")
  (let ((u:*unicode-backend-preference* '(unicode-backend-cl-unicode:cl-unicode-backend)))
    (format t "  with cl-unicode preferred: default => ~a, casefold => ~s~%"
            (name-of (u:default-unicode-backend)) (u:casefold "Straße")))
  (format t "  after: default => ~a~%" (name-of (u:default-unicode-backend))))

(defun demo-restarts ()
  (section "4. Failure paths: conditions and restarts")
  (format t "  U+2488 is disallowed in IDNA: ~a~%"
          (answer (lambda () (u:idna-map (format nil "a~cb" (code-char #x2488))))))
  (format t "  ... restart CONTINUE keeps it: ~s~%"
          (handler-bind ((u:unicode-idna-error #'continue))
            (u:idna-map (format nil "a~cb" (code-char #x2488)))))
  (format t "  ... restart USE-VALUE on a name: ~s~%"
          (handler-bind ((u:unicode-idna-error (lambda (c) (use-value "invalid.example" c))))
            (u:idna-name-to-ascii (format nil "a~cb.de" (code-char #x2488)))))
  (format t "  An explicit backend never falls through: ~a~%"
          (answer (lambda ()
                    (let ((native (find :native (u:unicode-backends) :key #'u:backend-tier)))
                      (if native
                          (u:idna-map "x" :backend native)
                          "(no :native backend on this Lisp)"))))))

(defun run-demos ()
  (demo-choice)
  (demo-tiers)
  (demo-preference)
  (demo-restarts)
  (format t "~&~%done~%"))
