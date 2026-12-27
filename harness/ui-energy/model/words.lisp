(in-package #:harness-demos-ui-energy/model)

;;;; Plans in plain words.

(defun rounded (number digits)
  "NUMBER with DIGITS digits after the point, half away from zero."
  (multiple-value-bind (whole part) (floor (floor (+ (* (abs number) (expt 10 digits)) 1/2)) (expt 10 digits))
    (format nil "~:[~;-~]~d~:[.~v,'0d~;~]" (minusp number) whole (zerop digits) digits part)))

(defun money (cents)
  (let ((text (rounded (/ cents 100) 2)))
    (if (minusp cents) (format nil "-€~a" (subseq text 1)) (format nil "€~a" text))))

(defun kilowatt-hours (number) (format nil "~a kWh" (rounded number 1)))

(defun spans (steps)
  "STEPS, which rise, as a list of (first . end) without gaps."
  (let ((spans '()))
    (dolist (step steps (nreverse spans))
      (if (and spans (= step (cdar spans)))
          (incf (cdar spans))
          (push (cons step (1+ step)) spans)))))

(defun span-words (steps)
  (format nil "~{~a~#[~; and ~:;, ~]~}"
          (loop for (first . end) in (spans steps) collect (format nil "~a to ~a" (clock first) (clock end)))))

(defun car-steps (plan)
  (loop for hour across (plan-day plan)
        when (and (>= (hour-step hour) (plan-from plan)) (plusp (hour-car hour)))
          collect (hour-step hour)))

(defun plan-words (plan)
  "Why the car charges when it does."
  (let ((deadline (clock (plan-deadline plan))) (steps (car-steps plan)))
    (ecase (plan-status plan)
      (:full "The car is full.")
      (:planned
       (let ((prices (loop for step in steps collect (price step))))
         (format nil "The car charges from ~a: the cheapest hours before ~a, at ~d to ~d cents a kWh."
                 (span-words steps) deadline (reduce #'min prices) (reduce #'max prices))))
      (:impossible
       (let ((need (- +car-capacity+ (nth-value 1 (levels-before (plan-day plan) (plan-from plan))))))
         (format nil "The car cannot be full by ~a. It still needs ~a and the charger can give it ~a by then. ~
                      The earliest is ~a, so it charges at once."
                 deadline (kilowatt-hours need) (kilowatt-hours (plan-reachable plan))
                 (clock (plan-earliest plan))))))))
