(in-package #:harness-demos-wasm)

;;; 7. Running modules: wasm-protocol 0.4.0's engine protocol on wasm-backend-lisp's
;;; interpreter. A module with a host import, calls, state, a trap, a host error taken
;;; with use-value, a link error fixed with use-value, fuel and depth, a spec file.

(defparameter *engine-wat* "(module
  (import \"host\" \"scale\" (func $scale (param i32) (result i32)))
  (memory (export \"mem\") 1)
  (global $calls (export \"calls\") (mut i32) (i32.const 0))
  ;; counts its calls in $calls, asks the host to scale the sum
  (func $add (export \"add\") (param $a i32) (param $b i32) (result i32)
    (global.set $calls (i32.add (global.get $calls) (i32.const 1)))
    (call $scale (i32.add (local.get $a) (local.get $b))))
  (func $div (export \"div\") (param i32 i32) (result i32)
    (i32.div_s (local.get 0) (local.get 1)))
  (func $fac (export \"fac\") (param i64) (result i64)
    (if (result i64) (i64.eqz (local.get 0))
      (then (i64.const 1))
      (else (i64.mul (local.get 0) (call $fac (i64.sub (local.get 0) (i64.const 1)))))))
  (func $down (export \"down\") (param i32) (result i32)
    (if (result i32) (i32.eqz (local.get 0))
      (then (i32.const 0))
      (else (call $down (i32.sub (local.get 0) (i32.const 1))))))
  (func (export \"half\") (param f64) (result f64)
    (f64.mul (local.get 0) (f64.const 0.5))))")

(defvar *scale-mode* :double
  "What the host function scale does: :double, or :fail to signal a Lisp error.")

(defun scale-host ()
  (stack-wasm:make-host-function
   '((:i32) (:i32))
   (lambda (x)
     (ecase *scale-mode*
       (:double (* 2 x))
       (:fail (error "scale: the host is out of paper"))))
   :name "scale"))

(defun trap-text (thunk)
  "The class and report of the wasm-error THUNK signals."
  (handler-case (progn (funcall thunk) nil)
    (stack-wasm:wasm-error (c) (list (type-of c) (princ-to-string c)))))

(defun demo-engine ()
  (section "7. Running it: wasm-backend-lisp's interpreter behind the engine protocol")
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :max-depth 100000))
         (module (stack-wasm:read-wat *engine-wat*))
         (instance (stack-wasm:instantiate engine module
                                           :imports `(("host" . (("scale" . ,(scale-host))))))))
    (format t "  engine ~a, capabilities ~s~%" (type-of engine) (stack-wasm:engine-capabilities engine))
    (check "add(2, 3): wasm adds, the Lisp host doubles" (stack-wasm:invoke instance "add" '(2 3)) '(10))
    (check "add(#xFFFFFFFF, 1): unsigned in, signed out" (stack-wasm:invoke instance "add" '(#xFFFFFFFF 1)) '(0))
    (check "fac(20), i64" (stack-wasm:invoke instance "fac" '(20)) '(2432902008176640000))
    (let ((r (first (stack-wasm:invoke instance "half" '(3)))))
      (check "half(3): floats come back as bit patterns" (list (stack-wasm:wasm-float-kind r)
                                                              (stack-wasm:wasm-float-number r))
             '(:f64 1.5d0)))
    (let ((calls (stack-wasm:instance-export instance "calls"))
          (mem (stack-wasm:instance-export instance "mem")))
      (check "global $calls after two calls of add" (stack-wasm:global-value calls) 2)
      (setf (stack-wasm:global-value calls) 40)
      (stack-wasm:invoke instance "add" '(0 0))
      (check "after (setf global-value) 40 and one more call" (stack-wasm:global-value calls) 41)
      (stack-wasm:memory-write mem 16 (coerce #(104 105) '(vector (unsigned-byte 8))))
      (check "memory octets written and read from Lisp" (stack-wasm:memory-read mem 16 2) #(104 105))
      (check "memory size, pages" (stack-wasm:memory-size mem) 1))
    (format t "~&  A trap is a condition, signalled where it happens:~%")
    (let ((seen nil))
      (handler-case
          (handler-bind ((stack-wasm:wasm-trap
                           (lambda (c)
                             ;; runs before anything unwinds: the call is still in progress
                             (setf seen (list (stack-wasm:wasm-trap-message c)
                                              (stack-wasm:wasm-trap-path c))))))
            (stack-wasm:invoke instance "div" '(7 0)))
        (stack-wasm:wasm-integer-divide-by-zero (c)
          (format t "    ~a~%" c)))
      (check "seen by handler-bind at the trap site (message, path)" seen
             '("integer divide by zero" (:body 2))))
    (check "i32.div_s overflow" (first (trap-text (lambda () (stack-wasm:invoke instance "div" (list (- (expt 2 31)) -1)))))
           'stack-wasm:wasm-integer-overflow)
    (format t "~&  A host function fails: wasm-host-error, taken with use-value:~%")
    (let ((result (let ((*scale-mode* :fail))
                    (handler-bind ((stack-wasm:wasm-host-error
                                     (lambda (c)
                                       (format t "    ~a~%    cause: ~a~%" c (stack-wasm:wasm-host-error-cause c))
                                       (use-value '(99) c))))
                      (stack-wasm:invoke instance "add" '(1 2))))))
      (check "add(1, 2) with the host's result supplied by use-value" result '(99)))
    (format t "~&  A missing import: wasm-link-error, fixed with use-value:~%")
    (let ((fixed (handler-bind ((stack-wasm:wasm-link-error
                                  (lambda (c)
                                    (format t "    ~a~%" c)
                                    (use-value (scale-host) c))))
                   (stack-wasm:instantiate engine module))))
      (check "the instance linked with the supplied host function" (stack-wasm:invoke fixed "add" '(1 1)) '(4)))
    (format t "~&  Bounds: deep recursion on the interpreter's own frame stack, fuel:~%")
    (check "down(50000): 50 001 wasm frames, no Lisp recursion" (stack-wasm:invoke instance "down" '(50000)) '(0))
    (check "down(50000) with :max-depth 1000"
           (trap-text (lambda () (stack-wasm:invoke instance "down" '(50000) :max-depth 1000)))
           '(stack-wasm:wasm-call-stack-exhausted "call stack exhausted: func 4 $down, call (body 2 else 3)"))
    (check "fac(20) with :fuel 10" (first (trap-text (lambda () (stack-wasm:invoke instance "fac" '(20) :fuel 10))))
           'stack-wasm:wasm-fuel-exhausted))
  (section "8. The spec suite: wasm-protocol/conformance over wasm-backend-lisp")
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine))
         (files (wasm-protocol/conformance:spec-fixture-files))
         (start (get-internal-real-time))
         (reports (mapcar (lambda (f) (wasm-protocol/conformance:run-wast f engine)) files))
         (seconds (/ (- (get-internal-real-time) start) (float internal-time-units-per-second))))
    (dolist (name '("i32" "f64" "call_indirect" "traps"))
      (let ((r (find name reports :key #'wasm-protocol/conformance:wast-report-name :test #'search)))
        (format t "  ~a~%" (wasm-protocol/conformance:wast-report-summary r))))
    (format t "  ~d files in ~,1f s~%" (length reports) seconds)
    (check "failures over the whole wg-2.0 suite"
           (reduce #'+ reports :key (lambda (r) (length (wasm-protocol/conformance:wast-report-failures r))))
           0)))
