(defpackage #:harness-demos-canvas-wasm/tests
  (:use #:cl #:rove))
(in-package #:harness-demos-canvas-wasm/tests)

(defun sample (bytes x gain)
  (let* ((module (stack-wasm:validate-module (stack-wasm:read-wasm bytes)))
         (instance (stack-wasm:instantiate
                    (make-instance 'wasm-backend-lisp:lisp-engine) module)))
    (stack-wasm:wasm-float-number (first (stack-wasm:invoke instance "transform" (list x gain))))))

(deftest live-generation
  (let ((generation (live-chart:publish '(f64.mul (local.get 0) (local.get 1)))))
    (multiple-value-bind (first-bytes revision) (live-chart:current-module)
      (ok (= generation revision))
      (ok (= -0.75d0 (sample first-bytes -0.5d0 1.5d0)))
      (ok (= 0.25d0 (sample first-bytes 0.5d0 0.5d0)))
      (let* ((coefficient 0.125d0)
             (next (live-chart:publish
                    `(f64.add (f64.const ,coefficient)
                              (f64.mul (local.get 1)
                                       (f64.mul (local.get 0) (local.get 0)))))))
        (multiple-value-bind (bytes next-revision) (live-chart:current-module)
          (ok (< generation next))
          (ok (= next next-revision))
          (ng (equalp first-bytes bytes))
          (ok (= 0.5d0 (sample bytes -0.5d0 1.5d0)))
          (ok (= -0.75d0 (sample first-bytes -0.5d0 1.5d0))))))))

(deftest failed-generation-keeps-working-transform
  (let ((revision (live-chart:publish '(f64.neg (local.get 0)))))
    (ok (signals (live-chart:publish '(i32.const 4)) 'stack-wasm:wasm-validation-error))
    (multiple-value-bind (bytes after) (live-chart:current-module)
      (ok (= revision after))
      (ok (= -0.5d0 (sample bytes 0.5d0 1.0d0))))))
