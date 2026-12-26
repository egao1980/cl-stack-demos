(in-package #:harness-demos-wasm)

;;; 19. Where WAT came from: wasm-protocol 0.23.0. Macros over WAT forms
;;; (wasm-protocol#57), the line of a validation error (#6), text printed with
;;; the folding it was typed with (#7), spans of the long operations (#74), and
;;; from 0.22.0 the call handed over before it starts (#26).

(stack-wasm:define-wat-macro repeated ((var from below) &body items)
  "ITEMS once per value of VAR."
  (loop for i from from below below append (subst i var items)))

(stack-wasm:define-wat-macro sum-of (first &rest more)
  (if more `(i32.add ,first (sum-of ,@more)) first))

(defparameter *typed*
  "(module
  (func $mix (param $a i32) (result i32)
    local.get $a
    (i32.mul (i32.const 3))
    (i32.add (i32.const 1) (i32.const 2))
    i32.sub))")

(defparameter *wrong*
  "(module
  (func $ok)
  (func $half (param $n i32) (result i32)
    (i32.add (local.get $n)
             (i64.const 2))))")

(defun demo-source ()
  (section (format nil "19. Macros, positions, spans: wasm-protocol ~a"
                   (asdf:component-version (asdf:find-system "wasm-protocol"))))
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine))
         (m (stack-wasm:wat (module
                             (repeated (n 1 4) (global (mut i32) (i32.const n)))
                             (func $sum (export "sum") (result i32)
                               (sum-of (global.get 0) (global.get 1) (global.get 2)))
                             (func (export "spin") (loop $l (br $l)))))))
    (format t "~&  DEFINE-WAT-MACRO: (repeated (n 1 4) ...) and (sum-of ...) in a module:~%")
    (indented (stack-wasm:write-wat m))
    (check "wat-macroexpand of one call" (stack-wasm:wat-macroexpand '(sum-of (nop) (nop) (nop)))
           '((i32.add (nop) (sum-of (nop) (nop)))))
    (let ((instance (stack-wasm:instantiate engine m)))
      (check "sum() = 1 + 2 + 3" (stack-wasm:invoke instance "sum" '()) '(6))
      ;; interrupt exactly this call: no search through ENGINE-CALLS
      (check "an endless call, interrupted through :on-start"
             (handler-case (stack-wasm:invoke instance "spin" '() :fuel 1000000000
                                              :on-start #'stack-wasm:interrupt-call)
               (stack-wasm:wasm-interrupted () :interrupted))
             :interrupted)))
  (let ((m (stack-wasm:read-wat *typed*)))
    (format t "~&  Typed partly folded, printed :style :source:~%")
    (indented (stack-wasm:write-wat m :style :source))
    (check "and it reads back"
           (stack-wasm:wasm-equal m (stack-wasm:read-wat (stack-wasm:write-wat m :style :source))) t)
    (check "node-position of $mix"
           (multiple-value-list (stack-wasm:node-position (first (stack-wasm:module-funcs m)))) '(2 3)))
  (check "a validation error names the line"
         (validation-text (lambda () (stack-wasm:validate-module (stack-wasm:read-wat *wrong*))))
         "func 1 $half: i32.add (body 2): type mismatch: expected [i32 i32], got [i32 i64] (line 4, column 5)")
  (let ((stack-telemetry:*telemetry-backend* (stack-telemetry:make-recording-telemetry-backend)))
    (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                            (stack-wasm:read-wasm (stack-wasm:write-wasm (stack-wasm:read-wat *typed*))))
    (check "spans of a load"
           (mapcar #'stack-telemetry:telemetry-span-name
                   (reverse (stack-telemetry:recorded-spans stack-telemetry:*telemetry-backend*)))
           '("wasm.read" "wasm.validate" "wasm.instantiate"))))
