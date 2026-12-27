(in-package #:harness-demos-ui-energy/model)

;;;; The home and one hour of it. Everything here is made up.

(defconstant +hours+ 24)
(defconstant +noon+ 12 "What the clock says at step 0.")
(defconstant +feed-in+ 8 "Cents the grid pays for a kWh, at any hour.")

(defconstant +battery-capacity+ 10)
(defconstant +battery-power+ 3 "kW, in and out.")
(defconstant +battery-kept+ 9/10 "What is left of a kWh that goes into the battery.")
(defconstant +battery-start+ 4)

(defconstant +car-capacity+ 54)
(defconstant +car-power+ 36/5 "kW of the charger in the garage.")
(defconstant +car-start+ 108/5 "The car comes home at 40 percent.")
(defconstant +car-arrives+ 6 "18:00.")

(defun tenths (&rest numbers)
  (map 'vector (lambda (number) (/ number 10)) numbers))

(defparameter *sun*
  (tenths 46 44 38 29 18 8 2 0 0 0 0 0  0 0 0 0 0 0 2 8 17 27 36 43)
  "kWh from the roof in each hour, from noon.")
(defparameter *use*
  (tenths 6 5 4 5 7 12 21 24 19 14 9 5  3 3 3 3 3 4 9 15 11 7 5 6)
  "kWh the house uses in each hour, without the car.")
(defparameter *price*
  (vector 19 18 19 22 27 34 39 41 38 32 27 23  19 17 15 14 16 20 28 36 37 32 26 21)
  "Cents for a kWh from the grid in each hour.")

(defun sun (step) (aref *sun* step))
(defun house-use (step) (aref *use* step))
(defun price (step) (aref *price* step))

(defun clock (step)
  "The time at which STEP begins, as 7:00."
  (format nil "~d:00" (mod (+ +noon+ step) 24)))

(defstruct hour
  "What flowed in one hour, in kWh, so also the mean power in kW. BUY and SELL are the grid's,
CHARGE and DISCHARGE the battery's; BATTERY and CAR-LEVEL are the levels at the end."
  step sun use car charge discharge buy sell battery car-level price cost)

(defun run-hour (step battery car-level car charge discharge)
  "The hour STEP: the grid gives what is missing and takes what is left."
  (let* ((missing (- (+ (house-use step) car charge) (sun step) discharge))
         (buy (max 0 missing))
         (sell (max 0 (- missing))))
    (make-hour :step step :sun (sun step) :use (house-use step) :car car
               :charge charge :discharge discharge :buy buy :sell sell
               :battery (+ battery (- (* +battery-kept+ charge) discharge))
               :car-level (+ car-level car)
               :price (price step)
               :cost (- (* (price step) buy) (* +feed-in+ sell)))))

(defun battery-rule (step battery)
  "What a home battery does by itself: it stores what the house leaves of the sun and gives it back
to the house. -> charge, discharge"
  (let ((spare (- (sun step) (house-use step))))
    (if (plusp spare)
        (values (min spare +battery-power+ (/ (- +battery-capacity+ battery) +battery-kept+)) 0)
        (values 0 (min (- spare) +battery-power+ battery)))))

(defun levels-before (day step)
  "The levels of the battery and of the car when STEP begins."
  (if (zerop step)
      (values +battery-start+ +car-start+)
      (let ((hour (aref day (1- step))))
        (values (hour-battery hour) (hour-car-level hour)))))

(defun simulate (past car &optional charge discharge)
  "The day that begins with the hours PAST and goes on with what the car gets at each step of the
vector CAR. The battery follows CHARGE and DISCHARGE, or its own rule without them."
  (let ((day (make-array +hours+)))
    (replace day past)
    (loop for step from (length past) below +hours+
          do (multiple-value-bind (battery car-level) (levels-before day step)
               (multiple-value-bind (in out)
                   (if charge
                       (values (aref charge step) (aref discharge step))
                       (battery-rule step battery))
                 (setf (aref day step) (run-hour step battery car-level (aref car step) in out)))))
    day))

(defun day-cost (day)
  (reduce #'+ day :key #'hour-cost))
