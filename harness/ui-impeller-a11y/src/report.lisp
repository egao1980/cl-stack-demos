(in-package #:harness-demos-ui-impeller-a11y)

;;; Bookkeeping: what the transcript says and which self-checks failed. The script runs in a
;;; second Lisp on the private desktop, which gives these back as its value.

(defvar *checks* 0 "Results compared with what they should be.")
(defvar *failed* '() "The labels of the checks that did not hold, the newest first.")
(defvar *lines* '() "What was printed, the newest first.")

(defun out (control &rest arguments)
  (let ((text (let ((*print-pretty* nil)) (apply #'format nil control arguments))))
    (push text *lines*)
    (write-line text)
    (finish-output)))

(defun check (true label &rest arguments)
  "Count one self-check; print it only when it fails. Returns TRUE."
  (incf *checks*)
  (unless true
    (let ((label (apply #'format nil label arguments)))
      (push label *failed*)
      (out "  FAILED: ~a" label)))
  true)

(defmacro with-report (() &body body)
  "BODY with a record of its own -> its lines, the number of checks and the failed ones."
  `(let ((*checks* 0) (*failed* '()) (*lines* '()))
     ,@body
     (list :lines (reverse *lines*) :checks *checks* :failed (reverse *failed*))))

(defclass silent-log ()
  ()
  (:documentation "A log backend that writes nothing, since a record could quote a field."))

(defmethod log:backend-log ((backend silent-log) level logger-name message
                            &key fields layout format)
  (declare (ignore level logger-name message fields layout format))
  nil)

(defun silence-the-log ()
  (setf log:*log-backend* (make-instance 'silent-log) log:*log-async* nil))
