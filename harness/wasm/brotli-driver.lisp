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

(defun decompress-once (app &optional compressed (fuel 300000000))
  (let* ((mem (stack-wasm:instance-export app "memory"))
         (in (or compressed (make-array 25 :element-type '(unsigned-byte 8)
                                           :initial-contents '(31 255 255 0 228 193 49 212 102 13 63 30 140
                                                               65 213 123 0 64 98 81 243 200 234 217 123))))
         (stack "__wbindgen_add_to_stack_pointer")
         (ret (first (stack-wasm:invoke app stack '(-16))))
         (ptr (first (stack-wasm:invoke app "__wbindgen_malloc" (list (length in))))))
    (unwind-protect
         (progn
           (stack-wasm:memory-write mem ptr in)
           (stack-wasm:invoke app "decompress" (list ret ptr (length in)) :fuel fuel)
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

(defun prefix-input (file compressed-file)
  ;; More varied data than the two run-heavy payloads. The host only
  ;; reads files and checks bytes. The guest performs decompression.
  (let ((expected (make-array 65536 :element-type '(unsigned-byte 8)))
        (source (with-open-file (in compressed-file :element-type '(unsigned-byte 8))
                  (let ((bytes (make-array (file-length in) :element-type '(unsigned-byte 8))))
                    (assert (= (length bytes) (read-sequence bytes in)))
                    bytes))))
    (with-open-file (stream file :element-type '(unsigned-byte 8))
      (assert (= 65536 (read-sequence expected stream))))
    (values source expected)))
