;;;; app.lisp -- page one: a one-line REPL. One request per call.
;;;;
;;;; The hello-world of the study (harness/wasm-worker/hello/app.lisp), with what a
;;;; form prints and all its values in the answer. The world is saved with the
;;;; evaluator, so DEFUN and DEFVAR at the prompt work. In the worker, JavaScript
;;;; calls SERVE by name. The world stays loaded between calls, so *CALLS* counts
;;;; them and definitions stay.

(defpackage #:wasm-hello
  (:use #:cl)
  (:export #:serve #:hello #:*calls*))

(in-package #:wasm-hello)

(defvar *calls* 0
  "Requests answered since the world was loaded.")

(defun hello (name)
  "The computed value the page asks for."
  (format nil "Hello, ~A, from ~A ~A on ~A (call ~D, 2^100 = ~D)"
          name (lisp-implementation-type) (lisp-implementation-version)
          (machine-type) *calls* (expt 2 100)))

(defun answer (request)
  "Evaluate the request, one form as text, in this package. The answer is what the form
printed, then its values, one per line; or the condition."
  (let ((*package* (find-package '#:wasm-hello))
        (*read-eval* nil)
        (output (make-string-output-stream)))
    (handler-case
        (let ((values (let ((*standard-output* output))
                        (multiple-value-list (eval (read-from-string request))))))
          (format nil "ok ~A~{~S~^~%~}" (get-output-stream-string output) values))
      (error (condition)
        (format nil "error ~A~A: ~A" (get-output-stream-string output)
                (type-of condition) condition)))))

(defun serve (request)
  "Answer REQUEST, a string, with a string. The page's worker calls this."
  (incf *calls*)
  (answer request))
