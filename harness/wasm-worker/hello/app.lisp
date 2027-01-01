;;;; app.lisp -- the Lisp side of the hello-world: one request per call.
;;;;
;;;; `cl-repo bundle` loads it on the WebAssembly VM and saves the world. In the
;;;; worker, JavaScript calls SERVE by name with the request, a string, and gets
;;;; the answer, a string. The world stays loaded between calls, so *CALLS*
;;;; counts them.

(defpackage #:wasm-hello
  (:use #:cl)
  (:export #:serve #:hello #:page-url #:*calls*))

(in-package #:wasm-hello)

(defvar *calls* 0
  "Requests answered since the world was loaded.")

(defun hello (name)
  "The computed value the page asks for."
  (format nil "Hello, ~A, from ~A ~A on ~A (call ~D, 2^100 = ~D)"
          name (lisp-implementation-type) (lisp-implementation-version)
          (machine-type) *calls* (expt 2 100)))

(defun page-url ()
  "The URL of the page, which only JavaScript knows: Lisp asks it."
  (miser-sys:host-call "page.url" ""))

(defun answer (request)
  "Evaluate the request, one form as text, in this package."
  (let ((*package* (find-package '#:wasm-hello))
        (*read-eval* nil))
    (handler-case (format nil "ok ~S" (eval (read-from-string request)))
      (error (condition)
        (format nil "error ~A: ~A" (type-of condition) condition)))))

(defun serve (request)
  "Answer REQUEST, a string, with a string. The page's worker calls this."
  (incf *calls*)
  (answer request))
