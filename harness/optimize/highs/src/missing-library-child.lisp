;;;; Run by section 7 of the tour in a child Lisp, never loaded by the system.
;;;; The parent sets CL_SOURCE_REGISTRY so that "cl-stack-highs" is a copy of
;;;; the binding's sources with no native library beside it, unsets
;;;; CL_STACK_HIGHS_NATIVE, and names the real library in HIGHS_DEMO_LIBRARY.

(require :asdf)

(defvar *say* *standard-output*)

(defmacro quietly (&body body)
  `(let ((*standard-output* (make-broadcast-stream)))
     ,@body))

;; The package of the condition must exist before the next form is read.
(quietly (asdf:load-system "asdf-native"))

(handler-bind
    ((asdf-native:native-library-not-found
       (lambda (condition)
         (format *say* "signalled  ~s (an ERROR: ~s)~%"
                 (type-of condition) (typep condition 'error))
         (format *say* "report     ~a~%" condition)
         (format *say* "restarts~%~{  ~a~%~}"
                 ;; the innermost of each name: those of asdf-native
                 (loop for name in '(use-value continue)
                       for restart = (find-restart name condition)
                       when restart
                         collect (format nil "~s: ~a" name restart)))
         (format *say* "handler    (use-value <the library's pathname>)~%")
         (use-value (pathname (uiop:getenv "HIGHS_DEMO_LIBRARY")) condition))))
  (quietly (asdf:load-system "cl-stack-highs")))

(format *say* "loaded     (cl-stack-highs:highs-version) => ~s~%"
        (uiop:symbol-call '#:cl-stack-highs '#:highs-version))
(finish-output *say*)
(uiop:quit 0)
