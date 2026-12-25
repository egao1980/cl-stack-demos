(defpackage #:harness-demos-runtime
  (:use #:cl)
  (:local-nicknames (#:proc #:process-protocol))
  (:export #:run-demos))

(in-package #:harness-demos-runtime)

(defun environment-demo ()
  "process-protocol 0.15.0 ENVIRONMENT: this process's NAME=VALUE list as the
base of a child's environment, and a bad entry refused."
  (let ((env (proc:environment)))
    (assert (find-if (lambda (s) (eql 0 (search "PATH=" s))) env))
    (format t "[ok] environment: ~d NAME=VALUE entries, PATH among them~%" (length env))
    ;; :replace gives the child exactly this list: the inherited one plus a token.
    (multiple-value-bind (status out)
        (proc:run '("sh" "-c" "printf '%s' \"$DEMO_TOKEN\"")
                  :env (cons "DEMO_TOKEN=from-the-parent" env) :env-mode :replace
                  :output :string)
      (unless (and (zerop status) (equal out "from-the-parent"))
        (error "child did not see DEMO_TOKEN: ~s ~s" status out))
      (format t "[ok] child built from (environment) + DEMO_TOKEN sees ~s~%" out))
    ;; Failure path: an entry without = is refused before any child starts.
    (handler-case (proc:merge-environment '("NO_EQUALS_SIGN") :base env)
      (proc:process-error (e)
        (format t "[ok] bad entry refused: ~a (~(~a~))~%" e (type-of e))))
    t))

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
      (environment-demo)
      t)))
