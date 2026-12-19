(in-package #:harness-demos-wasm)

;;; 18. WAT as Lisp forms: wasm-protocol 0.18.0 (wasm-protocol#56). A module
;;; built with the WAT macro and backquote (a Lisp loop makes the functions),
;;; run on the interpreter, redefined with forms, the same module as literal
;;; WAT through the opt-in #w reader macro, and printed back as forms.

(defun squares-module (n)
  "A module with functions $sq0 ... $sq<N-1>, each returning i*i, and $sum
adding them all."
  (stack-wasm:wat
    `(module
      (:comment "@think one function per square, made by a Lisp loop")
      ,@(loop for i below n
              collect `(func (:id ,(format nil "sq~D" i)) (export ,(format nil "sq~D" i))
                         (result i32)
                         (i32.const ,(* i i))))
      (func $sum (export "sum") (result i32)
        ,(reduce (lambda (acc i) `(i32.add ,acc (call (:id ,(format nil "sq~D" i)))))
                 (loop for i from 1 below n collect i)
                 :initial-value '(call (:id "sq0")))))))

(defparameter *literal-squares*
  "#w(module
  ;;@think one function per square, made by a Lisp loop
  (func $sq0 (export \"sq0\") (result i32) (i32.const 0))
  (func $sq1 (export \"sq1\") (result i32) (i32.const 0x1))
  (func $sq2 (export \"sq2\") (result i32) (i32.const 4))
  (func $sum (export \"sum\") (result i32)
    (i32.add (i32.add (call $sq0) (call $sq1)) (call $sq2))))"
  "The module SQUARES-MODULE builds for 3, as literal WAT behind #w.")

(defun read-with-wat-syntax (string)
  (let ((*readtable* (stack-wasm:wat-readtable))
        (*package* (find-package '#:harness-demos-wasm)))
    (read-from-string string)))

(defun demo-forms ()
  (section (format nil "18. WAT as Lisp forms: wasm-protocol ~a"
                   (asdf:component-version (asdf:find-system "wasm-protocol"))))
  (let* ((m (squares-module 4))
         (engine (make-instance 'wasm-backend-lisp:lisp-engine))
         (instance (stack-wasm:instantiate engine m)))
    (format t "~&  The module the loop built, as WAT:~%")
    (indented (stack-wasm:write-wat m))
    (check "function names" (mapcar #'stack-wasm:func-name (stack-wasm:module-funcs m))
           '("sq0" "sq1" "sq2" "sq3" "sum"))
    (check "sq3() on the interpreter" (stack-wasm:invoke instance "sq3" '()) '(9))
    (check "sum() = 0 + 1 + 4 + 9" (stack-wasm:invoke instance "sum" '()) '(14))
    ;; redefine $sq3 with forms, a Lisp value spliced in
    (let ((cube (* 3 3 3)))
      (stack-wasm:redefine-fields instance `((func $sq3 (result i32)
                                               (:comment "now a cube")
                                               (i32.const ,cube)))))
    (check "after redefining $sq3 with forms: sq3()" (stack-wasm:invoke instance "sq3" '()) '(27))
    (check "and sum() calls the new body" (stack-wasm:invoke instance "sum" '()) '(32)))
  ;; the same module as literal WAT, through the reader macro
  (let ((form (read-with-wat-syntax *literal-squares*)))
    (format t "~&  #w reads the literal WAT as a form:~%")
    (indented (let ((*print-case* :downcase) (*print-right-margin* 100)
                    (*package* (find-package '#:harness-demos-wasm)))
                (prin1-to-string form)))
    (check "#w module = the module the loop built"
           (stack-wasm:wasm-equal (stack-wasm:read-wat-forms (list form)) (squares-module 3))
           t)
    (check "#w module = read-wat of the same text"
           (stack-wasm:wasm-equal (stack-wasm:read-wat-forms (list form))
                                  (stack-wasm:read-wat (subseq *literal-squares* 2)))
           t))
  ;; forms out: a module read from text, back as forms
  (let* ((m (stack-wasm:read-wat "(module
  (func $Mix (param $x f32) (result f32) ;; one and a half more
    (f32.add (local.get $x) (f32.const 1.5)))
  (memory 1)
  (data (i32.const 0) \"hi\\00\"))"))
         (forms (stack-wasm:wat-forms m :package (find-package '#:harness-demos-wasm))))
    (format t "~&  wat-forms of a module read from text:~%")
    (indented (let ((*print-case* :downcase) (*print-right-margin* 100)
                    (*package* (find-package '#:harness-demos-wasm)))
                (prin1-to-string forms)))
    (check "they read back to an equal module"
           (stack-wasm:wasm-equal m (stack-wasm:read-wat-forms forms)) t)
    (check "and survive the Lisp printer and reader"
           (stack-wasm:wasm-equal
            m (stack-wasm:read-wat-forms
               (let ((*package* (find-package '#:harness-demos-wasm)))
                 (read-from-string (prin1-to-string forms)))))
           t))
  ;; failure paths
  (format t "~&  Failure paths:~%")
  (let* ((skipped '())
         (m (handler-bind ((stack-wasm:wat-syntax-error
                             (lambda (c)
                               (push (princ-to-string c) skipped)
                               (invoke-restart 'stack-wasm:skip-field))))
              (stack-wasm:wat `(module (func $ok (result i32) (i32.const 1))
                                       (func $bad (i32.bogus))
                                       (func $also-ok))))))
    (format t "    a field with an unknown operator: ~a~%" (first skipped))
    (check "taken with skip-field: the other fields stay"
           (mapcar #'stack-wasm:func-name (stack-wasm:module-funcs m)) '("ok" "also-ok")))
  (let ((c (handler-case (read-with-wat-syntax "#w(func $f (; never closed")
             (stack-wasm:wat-reader-error (c) c))))
    (format t "    #w on unclosed WAT: ~a~%" c)
    (check "a wat-reader-error, also a reader-error, at read time"
           (and (typep c 'reader-error) (typep c 'stack-wasm:wat-syntax-error)) t)))
