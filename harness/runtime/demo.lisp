(defpackage #:harness-demos-runtime
  (:use #:cl)
  (:local-nicknames (#:proc #:process-protocol))
  (:export #:run-demos))

(in-package #:harness-demos-runtime)

(defun run-demos ()
  "Use the host's SBCL and check the child's version and clean package state."
  (let ((home (proc:lisp-home))
        (argv (proc:fresh-image-command)))
    (assert (and home (uiop:absolute-pathname-p home) (uiop:directory-exists-p home)))
    (format t "[ok] ~a ~a has a runtime home~%" (lisp-implementation-type) (lisp-implementation-version))
    (assert (and argv (uiop:absolute-pathname-p (first argv))))
    (multiple-value-bind (status out err)
        (proc:run (append argv
                          (list "--eval" "(assert (not (find-package :harness-demos-runtime)))"
                                "--eval" "(princ (lisp-implementation-version))"))
                  :output :string :error-output :string)
      (unless (and (zerop status)
                   (equal (string-trim '(#\Space #\Newline #\Return) out)
                          (lisp-implementation-version)))
        (error "Unexpected child result ~s ~s ~s" status out err))
      (format t "[ok] Clean child reported ~a without loading the demo~%" out)
      t)))
