;;;; markdown-protocol 0.6.0: a GFM note through parse, write and parse
;;;; again. RUN-DEMOS returns NIL when a check differs or a section stops
;;;; on an error.

(in-package #:harness-demos-markdown-gfm)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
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

(defun indented (text &optional (prefix "  | "))
  "Print TEXT line by line under PREFIX."
  (with-input-from-string (s text)
    (loop for line = (read-line s nil) while line
          do (out "~a~a~%" prefix line))))

(defun show-ast (blocks)
  (let ((*print-pretty* t) (*print-right-margin* 100) (*print-case* :downcase))
    (dolist (b blocks)
      (indented (with-output-to-string (s) (pprint b s)) "  "))))

;;; The note ------------------------------------------------------------------

(defparameter *note*
  "Release notes
=============

Shipped in **0.3.0**:

- [x] GFM tables
- [x] Footnotes[^spec]
- [ ] ~~Definition lists~~ (not in GFM)

| Corpus     | Passed | Total |
|:-----------|-------:|:-----:|
| CommonMark |    652 |   652 |
| GFM        |     23 |    23 |

Docs at www.commonmark.org and https://github.github.com/gfm/.

[^spec]: Footnotes follow cmark-gfm.
")

(defvar *ast* nil)

(defun demo-parse ()
  (out "  The note (Markdown source):~%")
  (indented *note*)
  (setf *ast* (md:parse-markdown *note* :extensions md:+gfm-extensions+))
  (out "~%  (parse-markdown note :extensions +gfm-extensions+)  ; ~s~%"
       md:+gfm-extensions+)
  (show-ast *ast*)
  (check (mapcar #'first *ast*)
         '(:heading :paragraph :bullet-list :table :paragraph :footnotes)
         "block kinds")
  (check (second (first *ast*)) 1 "setext === is level 1")
  (let ((items (third (third *ast*))))
    (check (mapcar (lambda (item) (first (second (first item)))) items)
           '((:checkbox t) (:checkbox t) (:checkbox nil))
           "task-list checkboxes"))
  (check (second (fourth *ast*)) '(:left :right :center) "table alignments")
  (check (find-if (lambda (x) (and (consp x) (eq (first x) :link)))
                  (second (fifth *ast*)))
         '(:link "http://www.commonmark.org" ("www.commonmark.org"))
         "www autolink gets http://")
  (out "~%  Plain CommonMark (:extensions ()) for contrast: ~d blocks, kinds ~s~%"
       (length (md:parse-markdown *note* :extensions '()))
       (mapcar #'first (md:parse-markdown *note* :extensions '()))))

(defun demo-round-trip ()
  (let* ((text (md:write-markdown *ast*))
         (again (md:parse-markdown text :extensions md:+gfm-extensions+)))
    (out "  (write-markdown ast):~%")
    (indented text)
    (out "~%  (equal ast (parse-markdown (write-markdown ast) :extensions +gfm-extensions+)) -> ~s~%"
         (equal *ast* again))
    (check (equal *ast* again) t "round trip is EQUAL")
    (let ((third-pass (md:write-markdown again)))
      (out "  writing the re-parsed AST gives the same text: ~s~%" (string= text third-pass))
      (check (string= text third-pass) t "write is stable"))))

(defun demo-unicode ()
  "Codes, so that this file reads the same in every encoding."
  (flet ((text (&rest codes) (map 'string #'code-char codes)))
    (loop for (name label definition)
            in (list (list "Greek" (text #x391 #x3A9) (text #x3B1 #x3C9))
                     (list "sharp s" (text #x1E9E) "SS")
                     (list "Cyrillic" (text #x416) (text #x436)))
          do (let ((ast (md:parse-markdown (format nil "[~a]~2%[~a]: /found~%" label definition))))
               (out "  ~10a [~a] finds the definition of [~a]: ~s~%" name label definition ast)
               (check ast `((:paragraph ((:link "/found" (,label))))) name)))
    ;; An opening * between a letter and punctuation is text; #xAB is punctuation.
    (let ((ast (md:parse-markdown (concatenate 'string "a*" (text #xAB) "b" (text #xBB) "*"))))
      (out "  no emphasis between a letter and a quotation mark: ~s~%" ast)
      (check (length (second (first ast))) 1 "flanking"))))

(defun demo-parity ()
  (out "  From markdown-protocol's own tests (tests/spec-test.lisp, corpora in tests/corpus/):~%")
  (out "    CommonMark 0.31.2 spec.json                  652 / 652~%")
  (out "    cmark-gfm 0.29.0.gfm.13 extension examples    23 / 23~%")
  (out "    markdown-it-py 4.3.0 + mdit-py-plugins GFM    34 / 38 (4 follow GFM)~%")
  (out "    round trip parse . write . parse = parse      100%~%"))

;;; Run -----------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '()) (*print-pretty* nil))
    (format t "~&markdown-protocol ~a (~a ~a, ~a): a GFM note~%"
            (asdf:component-version (asdf:find-system "markdown-protocol"))
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (section "1. Parse with +gfm-extensions+: the AST" (demo-parse))
    (section "2. write-markdown and parse again: an EQUAL AST" (demo-round-trip))
    (section "3. Letters and punctuation of other scripts" (demo-unicode))
    (section "4. Conformance (the library's own numbers)" (demo-parity))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
