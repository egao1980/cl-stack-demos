(in-package #:harness-demos-ui-energy/picture)

(defparameter *colors*
  '(:sun "#E69F00" :battery "#009E73" :car "#CC79A7" :house "#56B4E9" :grid "#D55E00")
  "One colour for each part of the home, everywhere. Black text can be read on each of them.")

(defun color (part) (getf *colors* part))

(defstruct flow
  "What one PART of the home does in one hour. POWER is in kW, DIRECTION :IN (to the house), :OUT
(from the house) or NIL, LEVEL how full it is when the hour begins, from 0 to 1, or NIL."
  part name power direction level words)

(defun kilowatts (power) (format nil "~,1f kW" power))

(defun percent (level) (format nil "~d %" (round (* 100 level))))

(defun flows (day step)
  "The five flows of the hour STEP of DAY. The house is the middle: what comes in goes out."
  (multiple-value-bind (battery car) (energy:levels-before day step)
    (let* ((hour (aref day step))
           (battery (/ battery energy:+battery-capacity+)) (car (/ car energy:+car-capacity+))
           (sun (energy:hour-sun hour)) (charge (energy:hour-charge hour))
           (discharge (energy:hour-discharge hour)) (car-power (energy:hour-car hour))
           (buy (energy:hour-buy hour)) (sell (energy:hour-sell hour))
           (away (< step energy:+car-arrives+)))
      (list (make-flow :part :sun :name "Roof" :power sun :direction (and (plusp sun) :in)
                       :words (if (plusp sun) "makes power" "dark"))
            (make-flow :part :battery :name "Battery" :power (max charge discharge)
                       :direction (cond ((plusp charge) :out) ((plusp discharge) :in))
                       :level battery
                       :words (format nil "~a, ~a full"
                                      (cond ((plusp charge) "charges") ((plusp discharge) "gives power") (t "rests"))
                                      (percent battery)))
            (make-flow :part :house :name "House" :power (energy:hour-use hour) :words "uses power")
            (make-flow :part :car :name "Car" :power car-power :direction (and (plusp car-power) :out)
                       :level (and (not away) car)
                       :words (if away
                                  (format nil "away until ~a" (energy:clock energy:+car-arrives+))
                                  (format nil "~:[parked~;charges~], ~a full" (plusp car-power) (percent car))))
            (make-flow :part :grid :name "Grid" :power (max buy sell)
                       :direction (cond ((plusp buy) :in) ((plusp sell) :out))
                       :words (cond ((plusp buy) (format nil "sells to you, ~d ct" (energy:hour-price hour)))
                                    ((plusp sell) (format nil "buys from you, ~d ct" energy:+feed-in+))
                                    (t "not needed")))))))

(defun picture-words (flows)
  "The picture as one sentence, for those who do not see it."
  (format nil "~{~a~^. ~}."
          (loop for flow in flows
                collect (format nil "~a ~a: ~a" (flow-name flow) (kilowatts (flow-power flow)) (flow-words flow)))))
