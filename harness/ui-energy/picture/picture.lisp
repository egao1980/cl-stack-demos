(in-package #:harness-demos-ui-energy/picture)

;;;; The house in the middle, the other four around it, and a line to each: its width is the power, its
;;;; arrow the direction, its label the number.

(defun places (width height)
  "Where things are in a picture of this size: a list of (name x y width height), the five parts as
squares around their circles and each label beside its line."
  (let* ((radius (min 56 (floor (min width height) 10)))
         (side (* 2 radius))
         (margin 6)
         (center-x (floor width 2)) (center-y (floor height 2))
         (reach-x (min (- center-x radius margin) 230))
         (reach-y (- center-y radius margin))
         (label-width (* radius 3/2)) (label-height (* radius 2/3))
         (beside 17))
    (flet ((circle (name x y) (list name (- x radius) (- y radius) side side))
           (label (name x y) (list name x y label-width label-height)))
      (let ((above (- center-y label-height beside)) (aside (+ center-x beside))
            (half-x (/ (- reach-x label-width) 2)) (half-y (/ (- reach-y label-height) 2)))
        (list (circle :house center-x center-y)
              (circle :sun center-x (- center-y reach-y)) (circle :battery center-x (+ center-y reach-y))
              (circle :grid (- center-x reach-x) center-y) (circle :car (+ center-x reach-x) center-y)
              (label :sun-label aside (- center-y half-y label-height))
              (label :battery-label aside (+ center-y half-y))
              (label :grid-label (- center-x half-x label-width) above)
              (label :car-label (+ center-x half-x) above))))))

(defun ink (color)
  "The draw colour of COLOR, #RRGGBB."
  (canvas:ensure-draw-color (canvas:parse-theme-color color)))

(defun line-width (power)
  "Pixels for POWER in kW."
  (if (zerop power) 1 (+ 2 (* 3/2 (min power 8)))))

(defun head-size (power)
  "The length of the arrow head for POWER in kW."
  (+ 8 (line-width power)))

(defun head-width (power)
  "The width of the arrow head for POWER in kW."
  (* 4/3 (head-size power)))

(defun middle (place)
  (destructuring-bind (x y width height) (rest place)
    (values (+ x (/ width 2)) (+ y (/ height 2)))))

(defun centered-text (string x middle width size weight)
  "One line of STRING in black, its middle at the height MIDDLE. Its box is 4/3 of its size high, as
the letters of these fonts are."
  (canvas:draw-text string x (- middle (* size 2/3))
                    (canvas:make-text-style :size size :weight weight :align :center :max-lines 1
                                            :line-height 4/3 :color (ink "#000000")
                                            :families '("Segoe UI" "sans-serif"))
                    :width width))

(defun disc (place part flow)
  "The circle of PART with its name, how full it is as a ring and as a number, or its own power."
  (destructuring-bind (x y width height) (rest place)
    (let* ((size (* width 9/50)) (level (flow-level flow)) (middle (+ y (/ height 2)))
           (second (cond ((eq part :house) (kilowatts (flow-power flow)))
                         (level (percent level)))))
      (append
       (list (canvas:draw-oval x y width height (canvas:make-fill-paint (ink (color part)))))
       (when (and level (plusp level))
         (list (canvas:draw-path (list (canvas:path-move (+ x (/ width 2)) (+ y 3))
                                       (canvas:path-arc (+ x 3) (+ y 3) (- width 6) (- height 6)
                                                        -90 (* 359 level)))
                                 (canvas:make-stroke-paint (ink "#000000") :width 2 :cap :round))))
       (list (centered-text (flow-name flow) x (if second (- middle (* size 5/8)) middle) width size 600))
       (when second
         (list (centered-text second x (+ middle (* size 5/8)) width size 600)))))))

(defun edge-points (house place)
  "The ends of the line between two circles: at the house, at the other one."
  (multiple-value-bind (x y) (middle house)
    (multiple-value-bind (to-x to-y) (middle place)
      (let ((radius (+ 2 (/ (fourth house) 2))) (dx (signum (- to-x x))) (dy (signum (- to-y y))))
        (values (+ x (* dx radius)) (+ y (* dy radius)) (- to-x (* dx radius)) (- to-y (* dy radius)) dx dy)))))

(defun arrow (x y dx dy size color)
  "A triangle whose tip is at (X, Y) and points along (DX, DY)."
  (let ((back-x (- x (* dx size))) (back-y (- y (* dy size))) (half (* 2/3 size)))
    (canvas:draw-path (list (canvas:path-move x y)
                            (canvas:path-line (+ back-x (* dy half)) (+ back-y (* dx half)))
                            (canvas:path-line (- back-x (* dy half)) (- back-y (* dx half)))
                            (canvas:path-close))
                      (canvas:make-fill-paint color))))

(defun connection (house place label flow)
  (multiple-value-bind (x y to-x to-y dx dy) (edge-points house place)
    (let ((color (ink (color (flow-part flow)))) (width (line-width (flow-power flow))))
      (if (null (flow-direction flow))
          (list (canvas:draw-line x y to-x to-y
                                  (canvas:make-stroke-paint (ink "#8A8F98") :width 1 :dashes '(3 5))))
          (let ((size (head-size (flow-power flow))) (in (eq :in (flow-direction flow))))
            (destructuring-bind (left top label-width label-height) (rest label)
              (list (if in
                        (canvas:draw-line (+ x (* dx size)) (+ y (* dy size)) to-x to-y
                                          (canvas:make-stroke-paint color :width width))
                        (canvas:draw-line x y (- to-x (* dx size)) (- to-y (* dy size))
                                          (canvas:make-stroke-paint color :width width)))
                    (if in
                        (arrow x y (- dx) (- dy) size color)
                        (arrow to-x to-y dx dy size color))
                    (canvas:draw-rounded-rect left top label-width label-height (/ label-height 2)
                                              (canvas:make-fill-paint color))
                    (centered-text (kilowatts (flow-power flow)) left (+ top (/ label-height 2))
                                   label-width (* label-height 27/50) 600))))))))

(defun flow-picture (flows width height)
  "FLOWS as a draw list of WIDTH by HEIGHT. Its colours can be seen on a light and on a dark ground."
  (let* ((places (places width height)) (house (assoc :house places)))
    (flet ((place (name) (assoc name places))
           (flow (part) (find part flows :key #'flow-part)))
      (apply #'canvas:make-draw-list
             (append (loop for (part label) in '((:sun :sun-label) (:battery :battery-label)
                                                 (:grid :grid-label) (:car :car-label))
                           append (connection house (place part) (place label) (flow part)))
                     (loop for part in '(:house :sun :battery :grid :car)
                           append (disc (place part) part (flow part))))))))
