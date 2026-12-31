;;;; app.lisp -- the Lisp side of the hello-world: one request per run.
;;;;
;;;; Loaded into a native Miser, which then saves the world with SERVE-ONE as
;;;; its toplevel. In the worker, JavaScript writes the request to /req, calls
;;;; the toplevel and reads /resp. The world stays loaded between calls, so
;;;; *CALLS* counts them.

(defpackage #:wasm-hello
  (:use #:cl)
  (:export #:serve-one #:hello #:*calls*))

(in-package #:wasm-hello)

(defvar *calls* 0
  "Requests answered since the world was loaded.")

(defun hello (name)
  "The computed value the page asks for."
  (format nil "Hello, ~A, from ~A ~A on ~A (call ~D, 2^100 = ~D)"
          name (lisp-implementation-type) (lisp-implementation-version)
          (machine-type) *calls* (expt 2 100)))

(defun slurp (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in)))))

(defun answer (request)
  "Evaluate the request, one form as text, in this package."
  (let ((*package* (find-package '#:wasm-hello))
        (*read-eval* nil))
    (handler-case (format nil "ok ~S" (eval (read-from-string request)))
      (error (condition)
        (format nil "error ~A: ~A" (type-of condition) condition)))))

(defun serve-one ()
  "Toplevel: answer the request in /req into /resp."
  (incf *calls*)
  (let ((response (answer (slurp "/req"))))
    (with-open-file (out "/resp" :direction :output :if-exists :supersede
                                 :external-format :utf-8)
      (write-string response out))))
