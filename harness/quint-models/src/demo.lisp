;;;; Bookkeeping shared by the sections. Every number printed is computed by
;;;; the run; CHECK compares a result with its expected value and the summary
;;;; reports the mismatches.

(in-package #:harness-demos-quint-models)

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun seconds-since (start)
  (/ (float (- (get-internal-real-time) start) 1d0) internal-time-units-per-second))

(defmacro timed (&body body)
  "(values seconds . BODY's values)."
  (let ((start (gensym "START")))
    `(let ((,start (get-internal-real-time)))
       (let ((values (multiple-value-list (progn ,@body))))
         (values-list (cons (seconds-since ,start) values))))))

(defun tally (items &key (key #'identity))
  "((item . count) ...) in first-seen order."
  (let ((counts '()))
    (dolist (x items (nreverse counts))
      (let* ((k (funcall key x)) (cell (assoc k counts :test #'equal)))
        (if cell (incf (cdr cell)) (push (cons k 1) counts))))))

(defun show-tally (counts)
  (format nil "~{~a~^ ~}" (loop for (k . n) in counts collect (format nil "~(~a~)=~d" k n))))

(defun trace-name (pathname)
  "session-01 for .../session-01.itf.json."
  (let ((name (pathname-name pathname)))
    (subseq name 0 (search ".itf" name))))

(defun squeeze (string)
  "STRING on one line, runs of whitespace as one space."
  (let ((words (uiop:split-string (substitute #\Space #\Newline string) :separator " ")))
    (format nil "~{~a~^ ~}" (remove "" words :test #'string=))))
