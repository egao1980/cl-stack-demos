(defpackage #:harness-demos-runtime
  (:use #:cl)
  (:local-nicknames (#:proc #:process-protocol))
  (:export #:run-demos #:save-demo-executable #:saved-main))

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

(defun saved-main ()
  "Entry point of the saved executable. Arguments: runtime, core, home of
the SBCL that saved it."
  (handler-case
      (destructuring-bind (runtime core home) uiop:*command-line-arguments*
        ;; Runtime and core are this executable: nothing to discover.
        (format t "[ok] saved executable, before: fresh-image-command ~s, lisp-home ~s~%"
                (proc:fresh-image-command) (proc:lisp-home))
        (assert (null (proc:fresh-image-command)))
        (proc:use-lisp-runtime :runtime runtime :core core :home home)
        (let ((*print-pretty* nil))
          (format t "[ok] use-lisp-runtime -> lisp-runtime ~s~%" (proc:lisp-runtime)))
        (let ((argv (proc:fresh-image-command)))
          (assert argv)
          (multiple-value-bind (status out)
              (proc:run (append argv (list "--eval" "(princ (lisp-implementation-version))"))
                        :output :string)
            (assert (zerop status))
            (format t "[ok] saved executable, after: child from ~a reported ~a; lisp-home ~a~%"
                    (file-namestring (first argv)) out (proc:lisp-home))))
        (uiop:quit 0))
    (error (e)
      (format t "saved executable failed: ~a~%" e)
      (uiop:quit 1))))

(defun save-demo-executable (path)
  "Save this image as an SBCL executable at PATH that starts in SAVED-MAIN."
  (setf uiop:*image-entry-point* #'saved-main)
  (uiop:dump-image path :executable t))

(defun explicit-runtime-demo (argv home)
  "process-protocol 0.16.0 USE-LISP-RUNTIME: a saved executable cannot find its
builder's runtime; it names runtime, core and home once, then
FRESH-IMAGE-COMMAND and LISP-HOME work again."
  (let* ((runtime (first argv))
         (core (second (member "--core" argv :test #'equal)))
         (dir (uiop:ensure-directory-pathname
               (uiop:merge-pathnames* "harness-demos-runtime/" (uiop:temporary-directory))))
         (exe (uiop:native-namestring (merge-pathnames "saved-demo" dir)))
         ;; The child finds this demo's systems where this image found them.
         (registry `(:source-registry
                     ,@(loop for name in (asdf:already-loaded-systems)
                             for d = (asdf:system-source-directory name)
                             when d collect (list :directory (uiop:native-namestring d)))
                     :inherit-configuration)))
    ;; Failure path: a relative name is refused and nothing changes.
    (handler-case (proc:use-lisp-runtime :runtime "sbcl")
      (proc:process-error (e)
        (format t "[ok] relative runtime refused: ~a (~(~a~))~%" e (type-of e))))
    (assert (equal (proc:lisp-runtime) '(:runtime nil :core nil :home nil)))
    (ensure-directories-exist dir)
    (multiple-value-bind (status out err)
        (proc:run (append argv
                          (list "--eval" "(require \"asdf\")"
                                "--eval" (let ((*package* (find-package :keyword)))
                                           (format nil "(asdf:initialize-source-registry '~s)" registry))
                                "--eval" "(asdf:load-system \"harness-demos-runtime\")"
                                "--eval" (format nil "(harness-demos-runtime:save-demo-executable ~s)" exe)))
                  :output :string :error-output :string)
      (declare (ignore out))
      (unless (and (zerop status) (probe-file exe))
        (error "saving the executable failed: ~s ~a" status err)))
    (format t "[ok] saved an SBCL executable from a clean child~%")
    (multiple-value-bind (status out)
        (proc:run (list exe runtime core (uiop:native-namestring home)) :output :string)
      (write-string out)
      (unless (zerop status)
        (error "saved executable exited ~s" status)))
    (delete-file exe)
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
      (explicit-runtime-demo argv home)
      t)))
