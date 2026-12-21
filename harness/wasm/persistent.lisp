;;; Run in a dedicated process. Set PERSIST_CORE only to save and exit SBCL.
(load (merge-pathnames "brotli-driver.lisp" *load-truename*))
(in-package #:harness-demos-wasm/adaptive)

(defvar *trained-caches* nil)

(defun fixture-bytes (file &optional n)
  (with-open-file (in file :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (or n (file-length in)) :element-type '(unsigned-byte 8))))
      (assert (= (length bytes) (read-sequence bytes in)))
      bytes)))

(defun measure-engine (case phase cache)
  ;; Parse again for every row, even within a single Lisp process.
  (let* ((path (pathname (or (uiop:getenv "BROTLI_WASM") (error "Set BROTLI_WASM"))))
         (mixed (eq case :wasm))
         (source (and mixed (fixture-bytes (or (uiop:getenv "BROTLI_PREFIX")
                                               (error "Set BROTLI_PREFIX")))))
         (expected (and mixed (fixture-bytes path 65536)))
         (module (stack-wasm:read-wasm path))
         (start (get-internal-run-time))
         (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier (if (eq phase :predecoded) :predecoded :compiled)
                                                               :region-cache cache))
         (app (stack-wasm:instantiate engine module :imports (imports)))
         (setup (cpu-ms start)))
    (flet ((decode ()
             (multiple-value-bind (elapsed data)
                 (timed (lambda () (decompress-once app source)))
               (if mixed (assert (equalp data expected)) (check-output data))
               elapsed)))
      (let* ((cold (decode))
             (times (loop repeat 7 collect (decode)))
             (stats (wasm-backend-lisp:execution-statistics engine))
             (keys '(:region-cache-hits :region-cache-misses :region-cache-entries
                     :region-cache-evictions :compilation-deferrals :compilations
                     :region-compilations :region-backedges :nested-region-runs
                     :plan-bypasses :plan-evictions
                     :plan-index-hits :plan-index-skips :plan-restores
                     :plan-preparations :plan-index-entries)))
        (when (member phase '(:reuse :restored))
          (assert (plusp (getf stats :region-cache-hits))))
        (if (eq phase :predecoded)
            (assert (and (zerop (getf stats :compilations))
                         (plusp (getf stats :predecoded-runs))))
            (assert (plusp (getf stats :region-backedges))))
        (format t "~&~A ~A ~,3F ~,3F ~,3F ~,3F~{ ~D~}~%"
                case phase setup cold (fourth (sort (copy-list times) #'<))
                (reduce #'+ times :initial-value cold)
                (loop for key in keys collect (getf stats key 0)))
        (finish-output)))))

(defun run-cache-phase (phase)
  (format t "~&~A ~A / wasm-backend-lisp ~A~%"
          (lisp-implementation-type) (lisp-implementation-version)
          (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
  (format t "Input phase setup cold median total hits misses entries evictions deferrals compilations regions backedges nested bypasses plan-evictions direct skips restores preparations indexed~%")
  (dolist (pair *trained-caches*)
    (measure-engine (car pair) phase (cdr pair))))

#+sbcl
(defun resume-cache-demo ()
  (handler-case
      (progn (run-cache-phase :restored) (sb-ext:exit :code 0))
    (error (e) (format *error-output* "~&Restored demo failed. ~A~%" e)
               (sb-ext:exit :code 1))))

(defun train-caches ()
  (setf *trained-caches*
        (loop for case in '(:repeat :wasm)
              collect (cons case (make-instance 'wasm-backend-lisp:region-cache :capacity 128))))
  (run-cache-phase :empty)
  (run-cache-phase :reuse)
  (dolist (case '(:repeat :wasm)) (measure-engine case :predecoded nil)))

(train-caches)
#+sbcl
(let ((file (uiop:getenv "PERSIST_CORE")))
  (when file
    (when (probe-file file) (error "Choose an unused PERSIST_CORE path"))
    (finish-output)
    (sb-ext:save-lisp-and-die file :toplevel #'resume-cache-demo)))
