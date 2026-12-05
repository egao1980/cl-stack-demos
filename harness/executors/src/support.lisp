;;;; Output, self-checks, clocks and small task helpers.

(in-package #:harness-demos-executors)

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed.")
(defvar *failed-sections* '() "Sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title "")
  (finish-output))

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

;;; Clock. Worker threads do not see dynamic bindings, so the start time is
;;; a lexical value captured by the task closures.

(defun clock ()
  (get-internal-real-time))

(defun elapsed (t0)
  "Seconds since T0 (a value of CLOCK)."
  (/ (float (- (get-internal-real-time) t0) 1d0) internal-time-units-per-second))

(defmacro timed (&body body)
  "(values seconds . BODY's values)."
  (let ((start (gensym "START")))
    `(let ((,start (get-internal-real-time)))
       (let ((values (multiple-value-list (progn ,@body))))
         (values-list (cons (/ (float (- (get-internal-real-time) ,start) 1d0)
                               internal-time-units-per-second)
                            values))))))

(defun tenths (seconds)
  "SECONDS rounded to 0.1, as a string (the cross-check compares these)."
  (format nil "~,1f" (/ (round seconds 0.1) 10)))

(defun thread-name ()
  (bt:thread-name (bt:current-thread)))

(defmacro with-pool ((var &rest args) &body body)
  "A fresh thread pool, shut down (and joined) on exit."
  `(let ((,var (ex:make-thread-pool ,@args)))
     (unwind-protect (progn ,@body)
       (ex:executor-shutdown ,var :wait t))))

;;; A gate: tasks block on it until the demo opens it. Keeps the "running"
;;; and "queued" states deterministic without sleeping.

(defstruct (gate (:constructor make-gate ()))
  (lock (bt:make-lock "gate"))
  (cvar (bt:make-condition-variable :name "gate"))
  (open nil)
  (arrived 0))

(defun gate-wait (gate)
  "Note the arrival, then block until GATE opens."
  (bt:with-lock-held ((gate-lock gate))
    (incf (gate-arrived gate))
    (bt:condition-notify (gate-cvar gate))
    (loop until (gate-open gate)
          do (bt:condition-wait (gate-cvar gate) (gate-lock gate) :timeout 0.05))))

(defun gate-await-arrivals (gate n)
  "Block until N tasks are waiting on GATE."
  (bt:with-lock-held ((gate-lock gate))
    (loop until (>= (gate-arrived gate) n)
          do (bt:condition-wait (gate-cvar gate) (gate-lock gate) :timeout 0.05))))

(defun gate-open! (gate)
  (bt:with-lock-held ((gate-lock gate))
    (setf (gate-open gate) t)
    (bt:condition-notify (gate-cvar gate))))

;;; A recorder safe to call from many threads.

(defstruct (recorder (:constructor make-recorder ()))
  (lock (bt:make-lock "recorder"))
  (items '()))

(defun record (recorder item)
  (bt:with-lock-held ((recorder-lock recorder))
    (push item (recorder-items recorder)))
  item)

(defun recorded (recorder)
  (bt:with-lock-held ((recorder-lock recorder))
    (reverse (recorder-items recorder))))

;;; Our own error, so EQ tests mean something.

(define-condition boom (error)
  ((tag :initarg :tag :reader boom-tag))
  (:report (lambda (c s) (format s "boom ~a" (boom-tag c)))))
