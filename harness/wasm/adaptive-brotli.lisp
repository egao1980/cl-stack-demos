(load (merge-pathnames "adaptive-common.lisp" *load-truename*))
(in-package #:harness-demos-wasm/adaptive)

(defun imports ()
  ;; The fixed successful decode never needs the JS error/object bindings.
  ;; Reject unexpected host calls rather than simulating an answer.
  (list
   (cons "wbg"
         (loop for (name args results)
                 in '(("__wbindgen_is_undefined" 1 1)
                      ("__wbindgen_is_object" 1 1)
                      ("__wbindgen_string_new" 2 1)
                      ("__wbindgen_error_new" 2 1)
                      ("__wbindgen_json_serialize" 2 0)
                      ("__wbg_new_693216e109162396" 0 1)
                      ("__wbg_stack_0ddaca5d1abfb52f" 2 0)
                      ("__wbg_error_09919627ac0992f5" 2 0)
                      ("__wbindgen_object_drop_ref" 1 0)
                      ("__wbindgen_throw" 2 0))
               collect
               (let ((key name))
                 (cons key (stack-wasm:make-host-function
                            (list (make-list args :initial-element :i32)
                                  (make-list results :initial-element :i32))
                            (lambda (&rest params) (error "Host call ~A ~S" key params)))))))))

(defun decompress-once (app)
  (let* ((mem (stack-wasm:instance-export app "memory"))
         (in (make-array 25 :element-type '(unsigned-byte 8)
                         :initial-contents '(31 255 255 0 228 193 49 212 102 13 63 30 140
                                             65 213 123 0 64 98 81 243 200 234 217 123)))
         (stack "__wbindgen_add_to_stack_pointer")
         (ret (first (stack-wasm:invoke app stack '(-16))))
         (ptr (first (stack-wasm:invoke app "__wbindgen_malloc" (list (length in))))))
    (unwind-protect
         (progn
           (stack-wasm:memory-write mem ptr in)
           (stack-wasm:invoke app "decompress" (list ret ptr (length in)) :fuel 300000000)
           (let ((words (stack-wasm:memory-read mem ret 16)))
             (flet ((word (n)
                      (loop for i below 4 sum (ash (aref words (+ n i)) (* 8 i)))))
               (assert (zerop (word 12)))
               (assert (= 65536 (word 4)))
               (prog1 (stack-wasm:memory-read mem (word 0) (word 4))
                 (stack-wasm:invoke app "__wbindgen_free" (list (word 0) (word 4)))))))
      (stack-wasm:invoke app stack '(16)))))
(defun check-output (data)
  (assert (loop for b across data for i from 0
                always (= b (char-code (char "0123456789abcdef" (mod i 16)))))))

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
