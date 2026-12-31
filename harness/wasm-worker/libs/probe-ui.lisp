;;;; probe-ui.lisp -- does a ui-protocol run with ui-wire's two ends work on
;;;; the WebAssembly VM? Loads ui-wire/conformance and plays the handshake and
;;;; one event of ui-wire's README over a memory channel pair, with the run
;;;; stepped by hand (no threads). Run on the base world (ASDF and the source
;;;; registry are already set up by load-libs.lisp).

(in-package #:cl-user)

(push #p"/build/miser/build/modules/" miser-ext:*module-directories*)

(asdf:initialize-source-registry
 '(:source-registry (:tree #p"/deps/systems/") :ignore-inherited-configuration))

(asdf:initialize-output-translations
 '(:output-translations (t #p"/build/wasm-fasl/**/*.*") :ignore-inherited-configuration))

(defun try-load (system)
  (let ((start (get-internal-real-time)))
    (handler-case
        (progn (asdf:load-system system)
               (format t "~&loaded ~A in ~,1F s~%" system
                       (/ (- (get-internal-real-time) start)
                          (float internal-time-units-per-second)))
               t)
      (error (condition)
        (format t "~&FAILED ~A: ~A: ~A~%" system (type-of condition)
                (substitute #\Space #\Newline (princ-to-string condition)))
        nil))))

(defmacro step-and-show (form)
  `(format t "~&~S~%  => ~A~%" ',form
           (handler-case (format nil "~{~S~^, ~}" (multiple-value-list ,form))
             (error (condition)
               (format nil "~A: ~A" (type-of condition)
                       (substitute #\Space #\Newline (princ-to-string condition)))))))

(when (and (try-load "ui-protocol") (try-load "ui-protocol/headless")
           (try-load "ui-wire") (try-load "ui-wire/conformance"))
  (load "/libs/probe-ui-steps.lisp"))
