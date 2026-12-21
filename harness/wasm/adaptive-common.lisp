(require :asdf)
(asdf:load-system "wasm-backend-lisp")

(defpackage #:harness-demos-wasm/adaptive (:use #:cl))
(in-package #:harness-demos-wasm/adaptive)

(defun cpu-ms (start)
  (* 1000d0 (/ (- (get-internal-run-time) start) internal-time-units-per-second)))

(defun stats (engine)
  (let ((s (wasm-backend-lisp:execution-statistics engine)))
    (format t "~{ ~A~}~%"
            (mapcar (lambda (k) (getf s k "-"))
                    '(:cached-plans :cached-compilations :plan-evictions :compilation-evictions
                      :plan-bypasses :compilations :compiled-runs :loop-iterations))))
  (finish-output))

(defun timed (fn)
  (let* ((start (get-internal-run-time)) (value (funcall fn)))
    (values (cpu-ms start) value)))

(defun report (name tier engine setup first warm)
  (format t "~&~13A ~12A ~10,3F ~10,3F ~10,3F"
          name tier setup first (third (sort warm #'<)))
  (stats engine))
