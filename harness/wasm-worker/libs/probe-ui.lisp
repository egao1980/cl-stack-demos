;;;; probe-ui.lisp -- does a ui-protocol run with ui-wire's two ends work on
;;;; the WebAssembly VM? Plays the handshake and one event of ui-wire's README
;;;; over a memory channel pair, with the run stepped by hand (no threads).
;;;; probes.lisp loads it into a world that has ui-wire/conformance.

(in-package #:cl-user)

(defmacro step-and-show (form)
  `(format t "~&~S~%  => ~A~%" ',form
           (handler-case (format nil "~{~S~^, ~}" (multiple-value-list ,form))
             (error (condition)
               (format nil "~A: ~A" (type-of condition)
                       (substitute #\Space #\Newline (princ-to-string condition)))))))

(load (merge-pathnames "probe-ui-steps.lisp" *load-truename*))
