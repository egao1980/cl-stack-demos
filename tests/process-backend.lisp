;;;; A demo that names an HTTP client backend also needs a process backend:
;;;; http-protocol reads the Windows proxy settings through one and loads none
;;;; itself (0.17.0). Without it the first request there signals
;;;; HTTP-PROTOCOL:SYSTEM-PROXY-UNAVAILABLE, a loopback request too.
(in-package #:cl-stack-demos/tests)

(defun repository-file (path)
  "PATH, wild or not, in this repository."
  (merge-pathnames path (asdf:system-source-directory "cl-stack-demos")))

(defun harness-systems ()
  "A list (name folder dependency-name...) per system defined in harness/*/*.asd, read and not evaluated."
  (loop for file in (directory (repository-file "harness/*/*.asd"))
        append (loop with *read-eval* = nil
                     for form in (uiop:read-file-forms file)
                     when (and (consp form) (string-equal "defsystem" (first form)))
                       collect (list* (asdf:coerce-name (second form))
                                      (uiop:pathname-directory-pathname file)
                                      (remove nil (mapcar #'dependency-name
                                                          (getf (cddr form) :depends-on)))))))

(defun http-client-backend-p (name)
  (uiop:string-prefix-p "http-backend-" name))

(defun closure-has-process-backend-p (system folder)
  "True when a dependency of the harness SYSTEM in FOLDER brings a process backend.
Asks an image started in FOLDER, on the packages cl-repo resolves for it."
  ;; a shell line: cl-repo is a .cmd on Windows
  (let ((command (format nil "cl-repo run -- ros +Q run -- --non-interactive --no-userinit --eval \"(require :asdf)\" --load \"~A\" --eval \"(cl-stack-demos/closure:report-process-backend :~A)\""
                         (uiop:native-namestring (repository-file "tests/closure.lisp"))
                         system)))
    (multiple-value-bind (exit output error-output)
        (process-protocol:run command
                              :shell t :directory folder
                              :output :string :error-output :string)
      (unless (eql exit 0)
        (error "~A: exit code ~A~%~A~A" command exit output error-output))
      (search "process backends: process-backend-" output))))

(deftest harness-process-backend
  (let ((clients (remove-if-not (lambda (system) (some #'http-client-backend-p (cddr system)))
                                (harness-systems))))
    (ok clients "some demos name an HTTP client backend")
    (loop for (name folder . dependencies) in clients
          do (ok (or (some #'process-backend-p dependencies)
                     (closure-has-process-backend-p name folder))
                 (format nil "~A has a process backend (else add \"process-backend-uiop\" to its :depends-on)"
                         name)))))
