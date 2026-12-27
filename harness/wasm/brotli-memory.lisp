;;;; One process per tier, so the other tiers cannot retain the decoded module.
(load (merge-pathnames "brotli-driver.lisp" *load-truename*))
(in-package #:harness-demos-wasm/adaptive)

(defun load-decoder (file tier)
  (let ((module (stack-wasm:read-wasm file :compact (eq tier :compact))))
    (if (eq tier :compact) (wasm-backend-lisp:compact-module module) module)))

(let* ((file (pathname (or (uiop:getenv "BROTLI_WASM") (error "Set BROTLI_WASM"))))
       (input (or (uiop:getenv "BROTLI_PREFIX") (error "Set BROTLI_PREFIX")))
       (name (or (uiop:getenv "BROTLI_TIER") "compact"))
       (tier (or (find name '(:interpreter :compiled :compact) :test #'string-equal)
                 (error "Unknown tier ~S" name)))
       (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
       (module (load-decoder file tier))
       (imports (imports))
       (points (when (uiop:getenv "WASM_ALLOCATION_PHASES") (make-array 11)))
       (app (progn
              (when points (setf (svref points 0) (sb-ext:get-bytes-consed)))
              (stack-wasm:instantiate engine module :imports imports))))
  (when points (setf (svref points 1) (sb-ext:get-bytes-consed)))
  (multiple-value-bind (source expected) (prefix-input file input)
    (when points (setf (svref points 2) (sb-ext:get-bytes-consed)))
    (let ((start (get-internal-run-time)) (times '()))
      (dotimes (k 8)
        (assert (equalp expected (decompress-once app source)))
        (let ((now (get-internal-run-time)))
          (push (/ (* 1000d0 (- now start)) internal-time-units-per-second) times)
          (setf start now))
        (when points (setf (svref points (+ 3 k)) (sb-ext:get-bytes-consed))))
      (format t "BR-MS ~{~,1F~^ ~}~%" (reverse times))))
  (when points
    (format t "BR-BYTES ~D ~{~D~^ ~}~%"
            (- (svref points 1) (svref points 0))
            (loop for k from 2 below 10 collect (- (svref points (1+ k)) (svref points k)))))
  (format t "Brotli ~A on wasm-backend-lisp ~A matched 8 mixed decodes.~%"
          tier (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
  (sb-ext:gc :full t)
  (sb-ext:gc :full t)
  (room nil)
  (format t "Live Wasm memory ~D pages.~%"
          (stack-wasm:memory-size (stack-wasm:instance-export app "memory"))))
