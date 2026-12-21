(load (merge-pathnames "brotli-driver.lisp" *load-truename*))
(in-package #:harness-demos-wasm/adaptive)

(defun bench-pipeline (engine app tier)
  ;; A second module shares the decoder engine. Time a complete decode,
  ;; transfer to the second memory and accumulation of byte values.
  (let* ((start (get-internal-run-time))
         (reader (stack-wasm:instantiate
                  engine (stack-wasm:read-wat
                          "(module
                      (memory (export \"m\") 1)
                      (func (export \"sum\") (param i32) (result i32) (local i32)
                        loop
                          local.get 0 i32.const 1 i32.sub local.set 0
                          local.get 1 local.get 0 i32.load8_u i32.add local.set 1
                          local.get 0 br_if 0
                        end local.get 1))")))
         (mem (stack-wasm:instance-export reader "m"))
         (expected (* 4096 (loop for c across "0123456789abcdef" sum (char-code c))))
         (setup (cpu-ms start)))
    (flet ((run ()
             (let* ((start (get-internal-run-time))
                    (data (decompress-once app)))
               (stack-wasm:memory-write mem 0 data)
               (let* ((answer (stack-wasm:invoke reader "sum" '(65536))) (elapsed (cpu-ms start)))
                 (assert (equal (list expected) answer))
                 (check-output data)
                 elapsed))))
      (let* ((first (run)) (warm (loop repeat 5 collect (run))))
        (report "decode+sum" tier engine setup first warm)))))

(defun bench-brotli (file tier)
  (let* ((start (get-internal-run-time))
         (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
         (app (stack-wasm:instantiate engine (stack-wasm:read-wasm (pathname file)) :imports (imports)))
         (setup (cpu-ms start)))
    (flet ((run ()
             (multiple-value-bind (elapsed data) (timed (lambda () (decompress-once app)))
               (check-output data)
               elapsed)))
      (let* ((first (run)) (warm (loop repeat 5 collect (run))))
        (report "brotli" tier engine setup first warm)))
    (bench-pipeline engine app tier)))

(format t "~A ~A / wasm-backend-lisp ~A~%" (lisp-implementation-type) (lisp-implementation-version)
        (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
(dolist (tier '(:interpreter :predecoded :compiled))
  (bench-brotli (or (uiop:getenv "BROTLI_WASM") (error "Set BROTLI_WASM")) tier))
