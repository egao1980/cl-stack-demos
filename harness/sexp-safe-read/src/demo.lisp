(in-package #:harness-demos-sexp-safe-read)

;;;; sexp-protocol 0.4.0 (serdes-protocol#10): a safe reader for untrusted
;;;; S-expression text. Section 1 reads a policy settings file with an
;;;; allowlist of DSL words. Section 2 feeds it hostile text: every refusal is
;;;; a SEXP-UNSAFE-SYNTAX with a reason, signalled before anything runs, and
;;;; nothing is interned. Section 3 answers refusals with USE-VALUE. Section 4
;;;; decodes through SERDES-PROTOCOL:DECODE with a :SAFE backend. RUN-DEMOS
;;;; returns NIL when a check fails.

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *probe-called* nil "Set by PROBE's constructor: true once one ran.")

(defstruct probe (x (setf *probe-called* t)))

(defun banner (title)
  (format t "~&~%== ~a~%" title))

(defun show (label value)
  (let ((*package* (find-package '#:harness-demos-sexp-safe-read))
        (*print-case* :downcase))
    (format t "~&  ~a~%    => ~s~%" label value)))

(defun check (value expected what)
  (incf *checks*)
  (unless (equalp value expected)
    (incf *mismatches*)
    (format t "~&  !! ~a: got ~s, expected ~s~%" what value expected))
  value)

(defun reason-of (text &rest options)
  "The reason SAFE-READ-SEXP refuses TEXT with, or :READ when it reads."
  (handler-case (progn (apply #'safe-read-sexp text options) :read)
    (sexp-unsafe-syntax (c) (sexp-unsafe-syntax-reason c))))

(defun fresh-name ()
  (loop for name = (format nil "DEMO-PROBE-~36R" (random (expt 36 8)))
        unless (some (lambda (p) (nth-value 1 (find-symbol name p)))
                     (list-all-packages))
          return name))

(defun interned-p (name)
  (and (some (lambda (p) (nth-value 1 (find-symbol name p)))
             (list-all-packages))
       t))

(defparameter *settings*
  "(defpolicy project (:combining :forbid-overrides)
  (permit \"Bash(git *)\")
  (ask \"WebFetch(*)\")
  (forbid \"Read(.env)\" :reason |never ship secrets|))"
  "A policy settings file, as a user would write it.")

(defun section-1 ()
  (banner "1. A settings file read with an allowlist")
  (format t "~a~%" *settings*)
  (let ((form (safe-read-sexp *settings*
                              :symbols '(defpolicy permit forbid ask
                                         :combining :forbid-overrides :reason))))
    (show "(safe-read-sexp *settings* :symbols '(defpolicy permit forbid ask :combining ...))" form)
    (check (first form) 'defpolicy "DSL word read as our symbol")
    (check (second form) "PROJECT" "unknown word read as a string")
    (check (third form) '(:combining :forbid-overrides) "allowlisted keywords")
    (check (fourth (sixth form)) "never ship secrets" "|...| keeps its case")))

(defun section-2 ()
  (banner "2. Hostile text: refused before anything runs, nothing interned")
  (setf *probe-called* nil)
  (let ((name (fresh-name)))
    (dolist (case `(("#.(setf harness-demos-sexp-safe-read::*probe-called* t)" :read-eval)
                    ("#S(harness-demos-sexp-safe-read::probe)" :structure)
                    ("#+sbcl (permit \"*\")" :feature-expression)
                    ("#:hidden" :uninterned-symbol)
                    ("(#1=(x) #1#)" :label)
                    ("#P\"/etc/passwd\"" :dispatch-macro)
                    ("`(permit ,x)" :dispatch-macro)
                    (,(format nil "cl-user::~a" name) :qualified-symbol)
                    (,(format nil "no-such-package::~a" name) :qualified-symbol)
                    (,(make-string 5000 :initial-element #\() :depth)))
      (destructuring-bind (text reason) case
        (let ((got (reason-of text)))
          (format t "~&  ~40a  ~s~%"
                  (if (> (length text) 38) (format nil "~a... (~d chars)" (subseq text 0 10) (length text)) text)
                  got)
          (check got reason text))))
    (show "a constructor or #. ran" *probe-called*)
    (check *probe-called* nil "no constructor, no #.")
    (show (format nil "~a interned anywhere" name) (interned-p name))
    (check (interned-p name) nil "no symbol interned")
    (show "(reason-of \"rm-rf\" :unknown-symbol :error)" (reason-of "rm-rf" :unknown-symbol :error))
    (check (reason-of "rm-rf" :unknown-symbol :error) :unknown-symbol "strict symbols")
    (show "(typep <sexp-unsafe-syntax> 'serdes-decode-error)"
          (subtypep 'sexp-unsafe-syntax 'serdes:serdes-decode-error))
    (show "(safe-read-sexp \"(1 2\")"
          (handler-case (safe-read-sexp "(1 2")
            (serdes:serdes-decode-error (e) (type-of e))))))

(defun section-3 ()
  (banner "3. USE-VALUE: put a value in place of the refused datum")
  (let ((form (handler-bind ((sexp-unsafe-syntax
                               (lambda (c)
                                 (format t "~&  refused ~s, using :removed~%"
                                         (sexp-unsafe-syntax-reason c))
                                 (use-value :removed c))))
                (safe-read-sexp "(permit #.(launch) #S(probe :x 1) cl-user::x \"ok\")"
                                :symbols '(permit)))))
    (show "result" form)
    (check form '(permit :removed :removed :removed "ok") "use-value result"))
  (show "depth has no USE-VALUE"
        (handler-case (safe-read-sexp "((((1))))" :max-depth 3)
          (sexp-unsafe-syntax (c) (list (sexp-unsafe-syntax-reason c)
                                        (and (find-restart 'use-value c) t))))))

(defun section-4 ()
  (banner "4. serdes DECODE with a :safe backend")
  (let* ((serdes:*serdes-backend* (make-sexp-backend :safe t :symbols '(:on)))
         (serdes:*serdes-format* :sexp)
         (table (serdes:decode "(:object (\"mode\" . :on) (\"user\" . :admin) (\"note\" . :null))"
                               :format :sexp)))
    (show "mode / user / note" (list (gethash "mode" table) (gethash "user" table)
                                     (gethash "note" table)))
    (check (list (gethash "mode" table) (gethash "user" table) (gethash "note" table))
           '(:on "ADMIN" :null) "decoded values")
    (let ((name (fresh-name)))
      (show "decode of a qualified symbol"
            (handler-case (serdes:decode (format nil "(:object (\"k\" . cl-user::~a))" name)
                                         :format :sexp)
              (sexp-unsafe-syntax (c) (list (type-of c) (sexp-unsafe-syntax-reason c)))))
      (check (interned-p name) nil "decode interned nothing"))
    (show "use-value through decode"
          (handler-bind ((sexp-unsafe-syntax (lambda (c) (use-value 0 c))))
            (gethash "n" (serdes:decode "(:object (\"n\" . #.(+ 1 2)))" :format :sexp))))))

(defun section-5 ()
  (banner "5. :unknown-symbol as a function (sexp-protocol 0.5.0)")
  (let* ((calls '())
         (form (safe-read-sexp "(defpolicy plan-mode (permit :mode :Plan) \"MyPolicy\")"
                               :symbols '(defpolicy permit)
                               :unknown-symbol (lambda (name keywordp)
                                                 (push (list name keywordp) calls)
                                                 (string-downcase name)))))
    (show "words downcased, the string keeps its case" form)
    (check form '(defpolicy "plan-mode" (permit "mode" "plan") "MyPolicy") "function result")
    (show "calls (name keywordp)" (reverse calls))
    (check (reverse calls) '(("PLAN-MODE" nil) ("MODE" t) ("PLAN" t)) "function arguments"))
  (show "an error in the function"
        (handler-case (safe-read-sexp "rm-rf" :unknown-symbol (lambda (n k)
                                                                (declare (ignore k))
                                                                (error "no word ~a" n)))
          (serdes:serdes-decode-error (e) (type-of e))))
  (show "refused syntax never reaches the function"
        (reason-of "cl-user::x" :unknown-symbol (lambda (n k) (declare (ignore k)) n))))

(defparameter *policy-text*
  "(defpolicy plan-mode (:combining :forbid-overrides)
  (permit :action \"bash\" :resource (:prefix \"git \"))
  (forbid :action \"bash\" :when (sandbox :off)))"
  "A policy-protocol settings file.")

(defun decide (policy resource context)
  (policy:decision-effect
   (policy:evaluate-policy policy (policy:make-policy-request
                                   :action "bash" :resources (list resource)
                                   :context context))))

(defun section-6 ()
  (banner "6. policy-protocol 0.6.0: load-policy reads sexp through safe-read-sexp")
  (format t "~a~%" *policy-text*)
  (let ((logic:*logic-backend* (datalog:make-datalog-backend))
        (p (policy:load-policy *policy-text* :format :sexp)))
    (show "policy-name" (policy:policy-name p))
    (check (policy:policy-name p) "plan-mode" "bare name downcased")
    (show "git status / rm -rf / git push with sandbox off"
          (list (decide p "git status" '()) (decide p "rm -rf" '())
                (decide p "git push" '(("sandbox" "off")))))
    (check (list (decide p "git status" '()) (decide p "git push" '(("sandbox" "off"))))
           '(:permit :forbid) "decisions")
    (show "(defpolicy \"MyPolicy\" ()) name"
          (policy:policy-name (policy:load-policy "(defpolicy \"MyPolicy\" ())" :format :sexp)))
    (check (policy:policy-name (policy:load-policy "(defpolicy \"MyPolicy\" ())" :format :sexp))
           "MyPolicy" "string name keeps its case"))
  (let* ((name (fresh-name))
         (hostile (format nil "(defpolicy evil () (permit :when (cl-user::~a)) (ask :when (mode :~a)))"
                          name name)))
    (show "hostile policy (pkg::x)"
          (handler-case (policy:load-policy hostile :format :sexp)
            (policy:policy-syntax-error (c) (policy:policy-error-reason c))))
    (check (interned-p name) nil "load-policy interned nothing")
    (show "use-value in place of a refused policy"
          (handler-bind ((policy:policy-syntax-error (lambda (c) (use-value :no-policy c))))
            (policy:load-policy "(defpolicy p () #+sbcl (permit))" :format :sexp)))
    (check (handler-bind ((policy:policy-syntax-error (lambda (c) (use-value :no-policy c))))
             (policy:load-policy "(defpolicy p () #+sbcl (permit))" :format :sexp))
           :no-policy "use-value")
    (let ((kw (fresh-name)))
      (policy:load-policy (format nil "(defpolicy k () (ask :when (mode :~a)))" kw) :format :sexp)
      (show (format nil "keyword :~a interned" kw) (interned-p kw))
      (check (interned-p kw) nil "unknown keyword is a name"))))

(defun section-7 ()
  (banner "7. Read a message without waiting for the next one")
  (with-input-from-string (in "(1) 42 #| done |#")
    (flet ((next-message ()
             (safe-read-sexp in :preserve-whitespace t
                                :eof-error-p nil :eof-value :done)))
      (show "first message" (check (next-message) '(1) "list"))
      (show "separator still available" (check (eql #\Space (read-char in)) t "separator"))
      (show "second message" (check (next-message) 42 "integer"))
      (show "end after comment" (check (next-message) :done "clean end"))))
  (show "incomplete list"
        (check (handler-case (safe-read-sexp "(1" :preserve-whitespace t :eof-error-p nil)
                 (serdes:serdes-decode-error () :truncated))
               :truncated "incomplete input")))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (let ((ok t))
    (dolist (section '(section-1 section-2 section-3 section-4 section-5 section-6 section-7))
      (handler-case (funcall section)
        (error (e)
          (setf ok nil)
          (format t "~&  !! ~a stopped: ~a~%" section e))))
    (format t "~&~%~d checks, ~d mismatches~%" *checks* *mismatches*)
    (and ok (zerop *mismatches*))))
