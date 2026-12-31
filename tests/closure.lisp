;;;; What a demo project's system brings in: ASDF only, so that
;;;; process-backend.lisp can load this file in a project's own image too.
(defpackage #:cl-stack-demos/closure
  (:use #:cl)
  (:export #:dependency-name
           #:process-backend-p
           #:system-closure
           #:report-process-backend))

(in-package #:cl-stack-demos/closure)

(defun dependency-name (dependency)
  "The system name in DEPENDENCY, an entry of a :DEPENDS-ON; NIL when its :FEATURE is off here."
  (if (consp dependency)
      (ecase (first dependency)
        (:version (dependency-name (second dependency)))
        (:feature (when (uiop:featurep (second dependency))
                    (dependency-name (third dependency))))
        (:require nil))
      (asdf:coerce-name dependency)))

(defun process-backend-p (name)
  "True when the system NAME is a backend of process-protocol."
  (uiop:string-prefix-p "process-backend-" name))

(defun system-closure (name)
  "The names of the system NAME and of all it depends on. Loads none of them."
  (let ((seen (make-hash-table :test 'equal)))
    (labels ((visit (name)
               (unless (gethash name seen)
                 (setf (gethash name seen) t)
                 (let ((system (asdf:find-system name)))
                   (dolist (dependency (asdf:system-depends-on system))
                     (let ((name (dependency-name dependency)))
                       (when name (visit name))))))))
      (visit (asdf:coerce-name name)))
    (loop for name being the hash-keys of seen collect name)))

(defun report-process-backend (name)
  "Print the process backends the system NAME brings in, after a marker."
  (format t "~&process backends: ~{~A~^ ~}.~%"
          (remove-if-not #'process-backend-p (system-closure name))))
