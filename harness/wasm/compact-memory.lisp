;;;; SBCL retained heap measurements, separate from execution timing.
(require :asdf)
(asdf:load-system "wasm-backend-lisp")

(asdf:load-system "concurrency-protocol")

(defpackage #:harness-demos-wasm/compact-memory (:use #:cl))
(in-package #:harness-demos-wasm/compact-memory)

(defvar *kept-module* nil)

(defun census (label)
  ;; A second pass clears temporary roots left after the preceding phase.
  (sb-ext:gc :full t)
  (sb-ext:gc :full t)
  (format t "~&~A~%" label)
  (room nil)
  (finish-output))

(declaim (notinline pack-current))
(defun pack-current ()
  (let ((start (get-internal-real-time))
        (before (sb-ext:get-bytes-consed)))
    (setf *kept-module* (wasm-backend-lisp:compact-module *kept-module*))
    (format t "Packing took ~,3F ms and allocated ~D bytes.~%"
            (* 1000d0 (/ (- (get-internal-real-time) start) internal-time-units-per-second))
            (- (sb-ext:get-bytes-consed) before))))

(defun measure (name file)
  (format t "~&~A~%" name)
  ;; End the loader thread before collecting so no parser stack roots
  ;; can keep the input buffer alive in the decoded measurement.
  (assert (concurrency-protocol:join-thread
           (concurrency-protocol:make-thread
            (lambda ()
              (setf *kept-module* (stack-wasm:read-wasm (pathname file)))
              t)
            :name "Read Wasm for heap census")))
  (census "Decoded")
  (pack-current)
  (census "Compact")
  (setf *kept-module* nil)
  (census "Released"))

(format t "SBCL ~A / wasm-backend-lisp ~A~%" (lisp-implementation-version)
        (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
;; Warm up class initialization and the binary reader before measuring.
(wasm-backend-lisp:compact-module
 (stack-wasm:read-wasm
  (stack-wasm:write-wasm (stack-wasm:read-wat "(module (func (result i32) i32.const 1))"))))
(let* ((root (uiop:getenv "CPYTHON_WASI_DIR"))
       (python (and root (merge-pathnames "python.wasm" (uiop:ensure-directory-pathname root))))
       (decoder (uiop:getenv "BROTLI_WASM")))
  (unless (or root decoder) (error "Set BROTLI_WASM or run sh cpython.sh memory"))
  (when python (measure "CPython" python))
  (when decoder (measure "Brotli" decoder))
  ;; Compare the writer's normalized binary outputs outside the heap measurements.
  (dolist (file (remove nil (list python decoder)))
    (let* ((raw (stack-wasm:read-wasm (pathname file)))
           (packed (wasm-backend-lisp:compact-module (stack-wasm:read-wasm (pathname file) :compact t)))
           (expected (stack-wasm:write-wasm raw)))
      (dolist (module (list raw packed))
        (let ((before (sb-ext:get-bytes-consed)))
          (stack-wasm:validate-module module)
          (format t "~A ~A validation allocated ~D bytes.~%"
                  (file-namestring file) (if (eq module raw) :decoded :compact)
                  (- (sb-ext:get-bytes-consed) before))))
      (assert (equalp expected (stack-wasm:write-wasm packed)))
      (format t "~A matched all ~D re-encoded bytes.~%" (file-namestring file) (length expected)))))
