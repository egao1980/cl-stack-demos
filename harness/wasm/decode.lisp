;;;; Compare reading and validating the same compact executable on both releases.
(require :asdf)
(asdf:load-system "wasm-backend-lisp")
(asdf:load-system "concurrency-protocol")

(defpackage #:harness-demos-wasm/decode (:use #:cl))
(in-package #:harness-demos-wasm/decode)

(defun sample (label thunk)
  (let ((start (get-internal-real-time))
        (before (sb-ext:get-bytes-consed)))
    (prog1 (funcall thunk)
      (format t "~A ~,3F ~D~%" label
              (/ (* 1000d0 (- (get-internal-real-time) start)) internal-time-units-per-second)
              (- (sb-ext:get-bytes-consed) before)))))

(defun load-code (file direct)
  ;; Keep this script usable with the original reader on the baseline release.
  (let* ((options (when direct (list :compact t)))
         (module (sample "Read" (lambda () (apply #'stack-wasm:read-wasm file options)))))
    (sample "Prepare" (lambda () (wasm-backend-lisp:compact-module module)))))

(defvar *kept* nil)

(defun census (phase)
  (sb-ext:gc :full t)
  (sb-ext:gc :full t)
  (format t "~A~%" phase)
  (room nil))

(defun measure (file direct)
  (format t "~A ~A on wasm-protocol ~A and wasm-backend-lisp ~A~%"
          (file-namestring file) (if direct :direct :tree)
          (asdf:component-version (asdf:find-system "wasm-protocol"))
          (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
  (format t "Phase elapsed-ms allocated-bytes~%")
  ;; Keep GC, formatting of the heap report and file preparation out of phase times.
  (assert
   (concurrency-protocol:join-thread
    (concurrency-protocol:make-thread
     (lambda ()
       (setf *kept* (load-code file direct))
       (assert (eq *kept* (sample "Validate" (lambda () (stack-wasm:validate-module *kept*)))))
       t)
     :name "Load and validate Wasm")))
  (format t "Functions ~D~%" (length (stack-wasm:module-funcs *kept*)))
  (census "Loaded")
  (setf *kept* nil)
  (census "Released"))

(let* ((file (pathname (or (uiop:getenv "DECODE_WASM") (error "Set DECODE_WASM"))))
       (mode (or (uiop:getenv "DECODE_MODE") "direct")))
  (unless (member mode '("direct" "tree") :test #'string=)
    (error "Unknown DECODE_MODE ~S" mode))
  (measure file (string= mode "direct")))
