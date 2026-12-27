(in-package #:harness-demos-ui-impeller-windows)

;;; Bookkeeping: the transcript and the self-checks.

(defvar *checks* 0 "Results compared with what they should be.")
(defvar *mismatches* 0 "Results that were not what they should be.")
(defvar *transcript* nil "The stream of demo-output.txt, or NIL. What it gets is printed as well.")

(defun out (control &rest arguments)
  (let ((line (apply #'format nil control arguments)))
    (dolist (stream (list *standard-output* *transcript*))
      (when stream
        (write-line line stream)
        (force-output stream)))))

(defun check (true label &rest arguments)
  "Count one self-check; print it only when it fails. Returns TRUE."
  (incf *checks*)
  (unless true
    (incf *mismatches*)
    (out "  MISMATCH: ~?" label arguments))
  true)

(defun check-equal (is should label)
  (check (equal is should) "~a: ~s and not ~s" label is should))

(defun stop-on-mismatch ()
  (unless (zerop *mismatches*)
    (error "~d of ~d checks failed." *mismatches* *checks*)))
