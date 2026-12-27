(in-package #:harness-demos-ui-energy/tests)

;;;; The picture of the flow: right directions, widths and numbers, and nothing on top of another.

(defparameter *pictures* '((500 360) (740 400) (330 330)) "The wide, the tablet and the phone size.")

(defun flow-of (part flows) (find part flows :key #'picture:flow-part))

(defun total-of (direction flows)
  (loop for flow in flows when (eq direction (picture:flow-direction flow)) sum (picture:flow-power flow)))

(deftest-parametrize flows-tell-the-hour ((messages) :rows (mapcar #'list *cases*))
  (let ((day (apply #'day-of messages)))
    (ok (loop for step below energy:+hours+
              for hour = (aref day step) for flows = (picture:flows day step)
              always (and (= (total-of :in flows)
                             (+ (total-of :out flows) (picture:flow-power (flow-of :house flows))))
                          (eq (picture:flow-direction (flow-of :grid flows))
                              (cond ((plusp (energy:hour-buy hour)) :in) ((plusp (energy:hour-sell hour)) :out)))
                          (eq (picture:flow-direction (flow-of :battery flows))
                              (cond ((plusp (energy:hour-discharge hour)) :in)
                                    ((plusp (energy:hour-charge hour)) :out)))
                          (= (picture:flow-power (flow-of :sun flows)) (energy:hour-sun hour))
                          (= (picture:flow-power (flow-of :car flows)) (energy:hour-car hour)))))))

(deftest levels-are-those-at-the-start-of-the-hour
  (let ((flows (picture:flows (day-of) 13)))
    (ok (= 3/100 (picture:flow-level (flow-of :battery flows))))
    (ok (equal "gives power, 3 % full" (picture:flow-words (flow-of :battery flows)))))
  (ok (= 4/10 (picture:flow-level (flow-of :battery (picture:flows (day-of) 0)))))
  (ng (picture:flow-level (flow-of :car (picture:flows (day-of) 0))) "the car is away"))

(deftest more-power-is-a-wider-line
  (ok (apply #'< (mapcar #'picture:line-width '(0 1/10 3/10 3 36/5)))))

(defun luminance (color)
  "The relative luminance of WCAG 2 of COLOR, #RRGGBB."
  (flet ((channel (start)
           (let ((value (/ (parse-integer color :start start :end (+ start 2) :radix 16) 255d0)))
             (if (<= value 0.04045d0) (/ value 12.92d0) (expt (/ (+ value 0.055d0) 1.055d0) 2.4d0)))))
    (+ (* 0.2126d0 (channel 1)) (* 0.7152d0 (channel 3)) (* 0.0722d0 (channel 5)))))

(deftest-parametrize black-can-be-read-on-each-colour ((part) :rows '((:sun) (:battery) (:car) (:house) (:grid)))
  (ok (<= 4.5d0 (/ (+ (luminance (picture:color part)) 0.05d0) 0.05d0))))

(defun overlap-p (a b)
  (destructuring-bind ((ax ay aw ah) (bx by bw bh)) (list (rest a) (rest b))
    (and (< ax (+ bx bw)) (< bx (+ ax aw)) (< ay (+ by bh)) (< by (+ ay ah)))))

(deftest-parametrize nothing-overlaps ((width height) :rows *pictures*)
  (let ((places (picture:places width height)))
    (ok (= 9 (length places)))
    (ok (loop for (place . more) on places never (some (lambda (other) (overlap-p place other)) more)))
    (ok (every (lambda (place)
                 (destructuring-bind (x y w h) (rest place)
                   (and (<= 0 x) (<= 0 y) (<= (+ x w) width) (<= (+ y h) height))))
               places))))

(deftest-parametrize no-arrow-head-reaches-a-label ((width height) :rows *pictures*)
  (let ((places (picture:places width height)) (half (/ (picture:head-width 8) 2)))
    (flet ((place (name) (rest (assoc name places))))
      (destructuring-bind (x y w h) (place :house)
        (let ((middle-x (+ x (/ w 2))) (middle-y (+ y (/ h 2))))
          (dolist (name '(:sun-label :battery-label))
            (ok (< (+ middle-x half) (first (place name)))))
          (dolist (name '(:grid-label :car-label))
            (destructuring-bind (left top label-width label-height) (place name)
              (declare (ignore left label-width))
              (ok (< (+ top label-height) (- middle-y half))))))))))

(deftest-parametrize the-picture-can-be-drawn ((width height) :rows *pictures*)
  (loop for messages in *cases*
        for day = (apply #'day-of messages)
        do (dotimes (step energy:+hours+)
             (let* ((flows (picture:flows day step))
                    (list (canvas-protocol:validate-draw-list (picture:flow-picture flows width height)))
                    (texts (loop for operation in list when (eq :text (first operation)) collect (second operation))))
               (unless (and (loop for flow in flows
                                  always (member (picture:flow-name flow) texts :test #'string=)
                                  always (or (null (picture:flow-direction flow))
                                             (member (picture:kilowatts (picture:flow-power flow)) texts
                                                     :test #'string=)))
                            (loop for operation in list
                                  for box = (canvas-protocol:draw-operation-bounds operation)
                                  always (or (null box)
                                             (destructuring-bind (x y w h) box
                                               (and (<= 0 x) (<= 0 y) (<= (+ x w) width) (<= (+ y h) height))))))
                 (fail (format nil "~a at ~a, ~a by ~a" messages step width height))))))
  (pass "every hour of every day has its names and numbers inside the picture"))
