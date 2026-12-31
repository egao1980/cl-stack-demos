;;;; load-libs.lisp -- try to load stack libraries into the world, on the
;;;; WebAssembly VM itself (Miser under Node), so that read-time features are
;;;; the target's (:wasm32 :emscripten), not the build machine's.
;;;;
;;;; Run after asdf.tape is loaded. Each system is tried on its own; the result
;;;; goes to /out/libs-report.txt and stays in CL-USER::*LIB-REPORT*.

(in-package #:cl-user)

(push #p"/build/miser/build/modules/" miser-ext:*module-directories*)

(asdf:initialize-source-registry
 '(:source-registry (:tree #p"/deps/systems/") :ignore-inherited-configuration))

;; /libs is a read-only mount: compiled files go to the build volume.
(asdf:initialize-output-translations
 '(:output-translations (t #p"/build/wasm-fasl/**/*.*") :ignore-inherited-configuration))

(defvar *lib-report* '()
  "One (SYSTEM LOADED-P SECONDS NOTE) per system tried, in order.")

(defun try-system (system)
  (let ((start (get-internal-real-time)))
    (multiple-value-bind (loaded note)
        (handler-case (progn (asdf:load-system system) (values t ""))
          (error (condition)
            (values nil (format nil "~A: ~A" (type-of condition) condition))))
      (let ((entry (list system loaded
                         (/ (- (get-internal-real-time) start)
                            (float internal-time-units-per-second))
                         (substitute #\Space #\Newline note))))
        (setf *lib-report* (append *lib-report* (list entry)))
        (format t "~&~:[FAILED~;loaded~] ~A in ~,1F s ~A~%" loaded system (third entry) (fourth entry))
        (finish-output)))))

(defun write-lib-report (path)
  (with-open-file (out path :direction :output :if-exists :supersede)
    (format out "~A ~A on ~A; features ~S~%"
            (lisp-implementation-type) (lisp-implementation-version) (machine-type)
            (intersection '(:wasm32 :emscripten :unix :linux :miser-jit) *features*))
    (dolist (entry *lib-report*)
      (destructuring-bind (system loaded seconds note) entry
        (format out "~:[FAILED~;loaded~] ~24A ~6,1F s ~A~%" loaded system seconds note)))))

(dolist (system '("json-protocol" "json-backend-jzon" "log-protocol" "html-protocol"
                  "toml-protocol" "cl-stack-pathlib" "datetime-protocol"
                  "event-protocol" "policy-protocol" "http-protocol"))
  (try-system system))

(write-lib-report "/out/libs-report.txt")
