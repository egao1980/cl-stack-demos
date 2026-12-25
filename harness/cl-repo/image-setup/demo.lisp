(defpackage #:harness-image-setup
  (:use #:cl)
  (:export #:run-demo #:no-image-setup #:image-setup-file))

(in-package #:harness-image-setup)

(define-condition no-image-setup (error)
  ((value :initarg :value :reader no-image-setup-value))
  (:report (lambda (c s)
             (format s "CL_REPO_IMAGE_SETUP names no file (~S): start this image with cl-repo test or cl-repo run"
                     (no-image-setup-value c)))))

(defun image-setup-file (&optional (value (uiop:getenv "CL_REPO_IMAGE_SETUP")))
  "The setup file cl-repo exported for this image. Restart USE-VALUE supplies another."
  (restart-case
      (if (and value (plusp (length value)) (probe-file value))
          value
          (error 'no-image-setup :value value))
    (use-value (file)
      :report "Use another setup file."
      file)))

(defun tidy (text)
  "TEXT with a leading home directory shown as ~/."
  (let ((home (namestring (user-homedir-pathname))))
    (if (uiop:string-prefix-p home text)
        (concatenate 'string "~/" (subseq text (length home)))
        text)))

(defparameter *probe*
  "(let ((*print-pretty* nil) (p (asdf:find-system \"harness-image-setup\" nil)) (a (asdf:find-system \"alexandria\" nil))) (format t \"~&~S~%\" (list :project (and p t) :alexandria (and a (namestring (asdf:system-source-file a))) :fasl (and a (namestring (asdf:apply-output-translations (asdf:system-source-file a)))))))"
  "Child form: what this child finds, printed as one plist line.")

(defun child-report (setup-file)
  "Start a plain SBCL (no init files), load SETUP-FILE when given, return the probe's plist."
  (let ((cmd (append (or (process-protocol:fresh-image-command) (error "No fresh-image command for this Lisp"))
                     (list "--eval" "(require :asdf)")
                     (when setup-file (list "--eval" (format nil "(load ~S)" (namestring setup-file))))
                     (list "--eval" *probe*))))
    (multiple-value-bind (status out err)
        (process-protocol:run cmd :output :string :error-output :string)
      (unless (eql status 0)
        (error "child exited ~A: ~A" status err))
      (let ((line (find-if (lambda (l) (uiop:string-prefix-p "(:PROJECT" l))
                           (uiop:split-string out :separator '(#\Newline)))))
        (unless line (error "no probe line in the child's output: ~A" out))
        (let ((*read-eval* nil)) (read-from-string line))))))

(defun run-demo ()
  "The image's setup, a child with it, a child without it, and the condition's restart."
  (let* ((file (image-setup-file))
         (parent-source (namestring (asdf:system-source-file "alexandria")))
         (parent-fasl (namestring (asdf:apply-output-translations (asdf:system-source-file "alexandria")))))
    (format t "~&== 1. The test image exports its setup~%CL_REPO_IMAGE_SETUP = ~A~%" (tidy file))
    (format t "parent alexandria: ~A~%parent fasl:       ~A~%" (tidy parent-source) (tidy parent-fasl))
    (format t "~&== 2. A plain child SBCL loads it~%")
    (let ((with (child-report file)))
      (format t "child finds harness-image-setup: ~A~%child alexandria: ~A~%child fasl:       ~A~%"
              (getf with :project) (tidy (getf with :alexandria)) (tidy (getf with :fasl)))
      (assert (getf with :project))
      (assert (equal (getf with :alexandria) parent-source))
      (assert (equal (getf with :fasl) parent-fasl))
      (format t "[ok] same systems, same fasl path as the test image~%"))
    (format t "~&== 3. The same child without the file~%")
    (let ((without (child-report nil)))
      (format t "child finds harness-image-setup: ~A~%child alexandria: ~A~%"
              (getf without :project) (getf without :alexandria))
      (assert (not (getf without :project)))
      (format t "[ok] without the file the child does not see the project~%"))
    (format t "~&== 4. No setup file: condition and restart~%")
    (let ((got (handler-bind ((no-image-setup
                                (lambda (c)
                                  (format t "signalled ~S: ~A~%" (type-of c) c)
                                  (invoke-restart 'use-value file))))
                 (image-setup-file ""))))
      (assert (equal got file))
      (format t "[ok] USE-VALUE restart supplied ~A~%" (tidy got)))
    t))
