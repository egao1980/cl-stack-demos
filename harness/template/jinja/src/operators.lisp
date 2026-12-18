;;;; template-backend-jinja 0.12.0 on template-protocol 0.13.0: every
;;;; operator generic takes the syntax of the template being rendered
;;;; first. Jinja puts Python's rules on its syntax class (bools are ints,
;;;; str % x); the Lisp IR syntax keeps the core rules; a small front end of
;;;; this demo owns one rule of its own. Expected Jinja outputs: Jinja 3.1.6
;;;; (SandboxedEnvironment) for the same sources.

(in-package #:harness-demos-template-jinja)

;;; A small front end of our own: "sheet" -------------------------------------
;;; "{a + b}" is (:value (:op "+" A B)), "{x}" (:value (:var "x")); a token
;;; is an integer, a 'quoted' string or a name. The rest is text.

(defclass sheet-syntax (tp:template-syntax) ()
  (:documentation "A spreadsheet-like front end: text that reads as a number
adds as one."))

(defun sheet-token (token)
  (cond ((every #'digit-char-p token) (parse-integer token))
        ((and (> (length token) 1) (char= (char token 0) #\'))
         (subseq token 1 (1- (length token))))
        ((string= token "true") :true)
        (t (list :var token))))

(defun sheet-tag (tag)
  (let* ((a (position #\Space tag))
         (b (and a (position #\Space tag :start (1+ a)))))
    (if b
        (list :value (list :op (subseq tag (1+ a) b)
                           (sheet-token (subseq tag 0 a))
                           (sheet-token (subseq tag (1+ b)))))
        (list :value (sheet-token tag)))))

(defmethod tp:parse-template ((syntax sheet-syntax) source &key name)
  (declare (ignore name))
  (let ((ops '()) (start 0))
    (loop for o = (position #\{ source :start start)
          do (let ((text (subseq source start (or o (length source)))))
               (when (plusp (length text)) (push (list :text text) ops)))
             (unless o (return))
             (let ((c (position #\} source :start o)))
               (push (sheet-tag (subseq source (1+ o) c)) ops)
               (setf start (1+ c))))
    (list* :template (list :syntax :sheet) (nreverse ops))))

(tp:register-syntax :sheet 'sheet-syntax)

(defun numeric-text (x)
  "The integer X reads as, when X is a string of digits; else NIL."
  (and (stringp x) (plusp (length x)) (every #'digit-char-p x) (parse-integer x)))

(defmethod tp:template-add ((syntax sheet-syntax) a b)
  "The sheet's own rule: a cell holding digits adds as a number."
  (if (or (numeric-text a) (numeric-text b))
      (tp:template-add syntax (or (numeric-text a) a) (or (numeric-text b) b))
      (call-next-method)))

;;; The demo ---------------------------------------------------------------------

(defparameter *python-rules*
  '(("{{ true + 1 }}" "2")
    ("{{ 1 == true }}" "True")
    ("{{ true * 3 }}" "3")
    ("{{ flag + flag }}" "2")
    ("{{ -true }}" "-1")
    ("{{ 2 ** true }}" "2")
    ("{{ true * 'ab' }}" "ab")
    ("{{ 7 // 2 }}" "3")
    ("{{ '%d items' % 3 }}" "3 items")
    ("{{ '%s/%s' % (1, 2) }}" "1/2")
    ("{{ '%(a)s and %(n)d' % d }}" "<x> and 3"))
  "Jinja sources and Jinja 3.1.6's output for them (DATA in OPERATOR-DATA).")

(defun operator-data ()
  (h "flag" t "d" (h "a" "<x>" "n" 3) "qty" "3"))

(defun render-as (syntax source &key (mode :compile) (data (operator-data)))
  "SOURCE (text or IR) compiled under SYNTAX and rendered; Jinja in a Jinja
environment (its globals: tuple, range …), the others in a plain one."
  (let ((tp:*template-compile-mode* mode)
        (env (if (eq syntax :jinja)
                 (j:make-jinja-environment :cache nil)
                 (tp:make-template-environment :cache nil))))
    (tp:render-template (tp:compile-template source :syntax syntax :env env) data)))

(defun render-error-text (thunk)
  "Run THUNK; the TEMPLATE-RENDER-ERROR it signals, printed, or :RENDERED."
  (handler-case (progn (funcall thunk) :rendered)
    (tp:template-render-error (c) (princ-to-string c))))

(defun demo-operators ()
  (out "a) Jinja: Python's operator rules on plain data (methods on jinja-syntax):~%")
  (dolist (row *python-rules*)
    (destructuring-bind (source expected) row
      (let ((compiled (render-as :jinja source))
            (interpreted (render-as :jinja source :mode :interpret)))
        (out "  ~32a => ~a~%" source compiled)
        (check compiled expected (format nil "~a = Jinja 3.1.6" source))
        (check interpreted compiled (format nil "~a interpreted = compiled" source)))))
  (out "~%b) The Lisp IR syntax keeps the core rules: true + 1 is refused.~%")
  (let ((ir '(:template (:syntax :lisp) (:text "total: ") (:value (:op "+" :true 1)))))
    (out "  ~s~%" ir)
    (dolist (mode '(:compile :interpret))
      (let ((text (render-error-text (lambda () (render-as :lisp ir :mode mode)))))
        (out "  ~(~a~): ~a~%" mode text)
        (check (and (search "unsupported operand" text) t) t
               (format nil "~(~a~): true + 1 is a render error" mode))))
    (out "  1 == true under :lisp => ~a (Jinja: True)~%" (render-as :lisp '(:template (:syntax :lisp) (:value (:op "==" 1 :true)))))
    (check (render-as :lisp '(:template (:syntax :lisp) (:value (:op "==" 1 :true)))) "False"
           "1 == true is false under :lisp")
    (out "  failure path: TEMPLATE-RENDER-ERROR answered with USE-VALUE:~%")
    (let ((got (handler-bind ((tp:template-render-error
                                (lambda (c)
                                  (out "    ~s: ~a~%    restarts: ~(~{~a~^ ~}~)~%" (type-of c) c
                                       (remove-duplicates (mapcar #'restart-name (compute-restarts c))
                                                          :from-end t))
                                  (use-value "n/a" c))))
                 (render-as :lisp ir))))
      (out "    rendered: ~a~%" got)
      (check got "total: n/a" "use-value replaces the value")))
  (out "~%c) EVALUATE-EXPRESSION takes the syntax too:~%")
  (let ((jinja (tp:evaluate-expression '(:op "+" :true 1) nil :syntax :jinja))
        (none (render-error-text (lambda () (tp:evaluate-expression '(:op "+" :true 1) nil)))))
    (out "  :syntax :jinja => ~s; no syntax => ~a~%" jinja none)
    (check jinja 2 "evaluate-expression under :jinja"))
  (out "~%d) A front end of our own, :sheet, owns one rule: a cell of digits adds as a number.~%")
  (let ((source "{qty} + 4 = {qty + 4}; {'10' + 5}"))
    (out "  source: ~a~%  IR: ~s~%" source (tp:parse-template (tp:find-syntax :sheet) source))
    (dolist (mode '(:compile :interpret))
      (let ((got (render-as :sheet source :mode mode)))
        (out "  ~(~a~): ~a~%" mode got)
        (check got "3 + 4 = 7; 15" (format nil "sheet ~(~a~)" mode)))))
  (out "  the same '3' + 4 elsewhere:~%")
  (let ((jinja (render-error-text (lambda () (render-as :jinja "{{ qty + 4 }}"))))
        (lisp (render-error-text
               (lambda () (render-as :lisp '(:template (:syntax :lisp) (:value (:op "+" (:var "qty") 4))))))))
    (out "    :jinja ~a~%    :lisp  ~a~%" jinja lisp)
    (check (and (search "unsupported operand" jinja) (search "unsupported operand" lisp) t) t
           "'3' + 4 is an error under :jinja and :lisp"))
  (let ((text (render-error-text (lambda () (render-as :sheet "{true + 1}")))))
    (out "  {true + 1} under :sheet (no bool rule of its own): ~a~%" text)
    (check (and (search "unsupported operand" text) t) t "sheet keeps the core rule for bools")))
