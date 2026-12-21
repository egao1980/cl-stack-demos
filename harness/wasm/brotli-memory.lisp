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
       (app (stack-wasm:instantiate engine (load-decoder file tier) :imports (imports))))
  (multiple-value-bind (source expected) (prefix-input file input)
    (dotimes (k 8)
      (assert (equalp expected (decompress-once app source)))))
  (format t "Brotli ~A on wasm-backend-lisp ~A matched 8 mixed decodes.~%"
          tier (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
  (sb-ext:gc :full t)
  (sb-ext:gc :full t)
  (room nil)
  (format t "Live Wasm memory ~D pages.~%"
          (stack-wasm:memory-size (stack-wasm:instance-export app "memory"))))
