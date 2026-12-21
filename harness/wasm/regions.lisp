;;; Compare cold and warmed decoding with the same Rust Wasm binary.
(load (merge-pathnames "brotli-driver.lisp" *load-truename*))
(in-package #:harness-demos-wasm/adaptive)

;; Brotli quality 9 applied to the byte generator in CHECK-TILES.
(defparameter *tiles*
  (make-array 78 :element-type '(unsigned-byte 8)
                 :initial-contents
                 '(129 248 255 7 32 15 198 237 29 1 27 112 0 20
                 40 142 137 82 48 114 200 246 38 116 205 24 8 65
                 66 132 137 16 37 70 60 77 71 19 210 48 41 13
                 83 210 48 45 13 51 210 48 43 13 115 210 48 47
                 141 105 227 165 49 73 99 146 198 36 141 73 26 147
                 52 38 215 61 7 248 0 0)))

(defun check-tiles (data)
  (assert (loop for b across data for i from 0
                always (= b (+ 65 (mod (+ (floor i 256) (floor (mod i 256) 32)) 16))))))

(defun region-report (name tier engine setup fn)
  (let* ((cold (funcall fn 0))
         (times (loop for i from 1 to 7 collect (funcall fn i)))
         (stats (wasm-backend-lisp:execution-statistics engine)))
    (format t "~&~10A ~12A ~9,3F ~9,3F ~9,3F ~9,3F~{ ~D~}~%"
            name tier setup cold (fourth (sort (copy-list times) #'<)) (reduce #'+ times :initial-value cold)
            (loop for key in '(:region-compilations :region-runs :region-backedges
                                :nested-region-runs :compilations :cached-compilations)
                  collect (getf stats key 0)))
    (finish-output)))

(defun decode-region (module tier name)
  (let* ((start (get-internal-run-time))
         (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
         (app (stack-wasm:instantiate engine module :imports (imports))))
    (region-report
     name tier engine (cpu-ms start)
     (lambda (i)
       (declare (ignore i))
       (let ((tiles (eq name :tiles)))
         (multiple-value-bind (elapsed data)
             (timed (lambda () (decompress-once app (and tiles *tiles*))))
           (if tiles (check-tiles data) (check-output data))
           elapsed))))))

(defun verify-switches (module)
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :compiled))
         (app (stack-wasm:instantiate engine module :imports (imports))))
    (dotimes (i 12)
      (if (oddp i) (check-tiles (decompress-once app *tiles*))
          (check-output (decompress-once app))))
    (format t "All bytes matched on 12 alternating decodes in one instance.~%")))

(defun verify-fuel (module &optional source expected)
  ;; Discard each instance after the stop. The two engines retain their
  ;; own plans, but a half-finished decode cannot affect the next sample.
  (let ((a (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :interpreter))
        (b (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :compiled))
        (limits (if source '(500000 1000000 2500000 4000000 6000000 8000000)
                    '(0 8192 100000 500000 999999 1000000 1000001
                      1900000 2500000 3100000 3500000 3600000))))
    (flet ((observe (engine limit)
             (let* ((app (stack-wasm:instantiate engine module :imports (imports)))
                    (mem (stack-wasm:instance-export app "memory"))
                    (stop (handler-case (progn (decompress-once app source limit) :finished)
                            (stack-wasm:wasm-fuel-exhausted (c)
                              (list (stack-wasm:idx-value (stack-wasm:wasm-trap-index c))
                                    (stack-wasm:wasm-trap-path c)
                                    (stack-wasm:instruction-op
                                     (stack-wasm:wasm-trap-instruction c)))))))
               (assert (consp stop))
               (values stop (stack-wasm:memory-read mem 0 (* 65536 (stack-wasm:memory-size mem)))))))
      (let ((result (decompress-once (stack-wasm:instantiate b module :imports (imports)) source)))
        (if source (assert (equalp result expected)) (check-output result)))
      (let ((before (getf (wasm-backend-lisp:execution-statistics b) :region-backedges)))
        (dolist (limit limits)
          (multiple-value-bind (where bytes) (observe a limit)
            (multiple-value-bind (site data) (observe b limit)
              (assert (equalp site where))
              (assert (equalp bytes data)))))
        (when before
          (assert (> (getf (wasm-backend-lisp:execution-statistics b) :region-backedges) before))))
      (format t "Brotli ~A matched the interpreter at ~D fuel limits, including trap sites and full memory.~%"
              (if source :wasm :repeat) (length limits)))))

(defun nested-region (tier)
  (let* ((start (get-internal-run-time))
         (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
         (app (stack-wasm:instantiate
               engine (stack-wasm:read-wat
                       "(module
                          (memory (export \"mem\") 1)
                          (func (export \"rows\") (param $n i32) (param $stop i32)
                                (result i32) (local $col i32) (local $i i32)
                            block
                              loop
                                i32.const 0 local.set $col
                                loop
                                  local.get $i local.get $stop i32.eq br_if 2
                                  local.get $col local.get $i i32.store8
                                  local.get $i i32.const 1 i32.add local.set $i
                                  local.get $col i32.const 1 i32.add local.tee $col
                                  i32.const 8 i32.lt_u br_if 0
                                end
                                local.get $n i32.const 1 i32.sub local.tee $n br_if 0
                              end
                            end local.get $i))")))
         (memory (stack-wasm:instance-export app "mem")))
    (region-report
     :nested tier engine (cpu-ms start)
     (lambda (i)
       (declare (ignore i))
       (multiple-value-bind (elapsed answer)
           (timed (lambda () (stack-wasm:invoke app "rows" '(16384 -1))))
         (assert (equal '(131072) answer))
         (assert (equalp #(248 249 250 251 252 253 254 255) (stack-wasm:memory-read memory 0 8)))
         elapsed)))
    (assert (equal '(1001) (stack-wasm:invoke app "rows" '(16384 1001))))
    (assert (equalp #(232 225 226 227 228 229 230 231) (stack-wasm:memory-read memory 0 8)))))

(defun decode-wasm-prefix (module file compressed-file)
  ;; More varied data than the two run-heavy payloads. The host only
  ;; reads files and checks bytes. The guest performs decompression.
  (let ((expected (make-array 65536 :element-type '(unsigned-byte 8)))
        (source (with-open-file (in compressed-file :element-type '(unsigned-byte 8))
                  (let ((bytes (make-array (file-length in) :element-type '(unsigned-byte 8))))
                    (assert (= (length bytes) (read-sequence bytes in)))
                    bytes))))
    (with-open-file (stream file :element-type '(unsigned-byte 8))
      (assert (= 65536 (read-sequence expected stream))))
    (dolist (tier '(:interpreter :compiled))
      (let* ((start (get-internal-run-time))
             (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
             (app (stack-wasm:instantiate engine module :imports (imports))))
        (region-report
         :wasm tier engine (cpu-ms start)
         (lambda (i)
           (declare (ignore i))
           (multiple-value-bind (elapsed data)
               (timed (lambda () (decompress-once app source)))
             (assert (equalp expected data))
             elapsed)))))
    (verify-fuel module source expected)))

(format t "~A ~A / wasm-backend-lisp ~A~%" (lisp-implementation-type) (lisp-implementation-version)
        (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
(format t "Input      tier             setup      cold    median     total regions entries backedges nested compiles resident~%")
(let* ((file (pathname (or (uiop:getenv "BROTLI_WASM") (error "Set BROTLI_WASM"))))
       (module (stack-wasm:read-wasm file))
       (prefix (uiop:getenv "BROTLI_PREFIX")))
  (dolist (tier '(:interpreter :compiled))
    (decode-region module tier :repeat)
    (decode-region module tier :tiles)
    (nested-region tier))
  (when prefix (decode-wasm-prefix module file prefix))
  (verify-switches module)
  (verify-fuel module))
