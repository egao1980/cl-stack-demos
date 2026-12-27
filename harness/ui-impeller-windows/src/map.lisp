(in-package #:harness-demos-ui-impeller-windows)

;;; The two drawings of the program, as draw lists: the map with the line a person drew, and the
;;; profile of that line. Units of the drawing; a hundred of them are a kilometre.

(defconstant +map-width+ 484)
(defconstant +map-height+ 270)
(defconstant +profile-height+ 104)

(defparameter *hills* '((330 80 230) (150 190 90) (440 210 120))
  "(X Y HEIGHT), the tops, in metres above the river.")

(defun height-at (x y)
  (loop for (top-x top-y height) in *hills*
        sum (* height (exp (- (/ (+ (expt (- x top-x) 2) (expt (- y top-y) 2)) 7000d0))))))

;;; A line is a list of points (X Y), the first one first.

(defun leg (from to)
  (sqrt (float (+ (expt (- (first to) (first from)) 2) (expt (- (second to) (second from)) 2)) 1d0)))

(defun line-length (points)
  (loop for (from to) on points
        while to sum (leg from to)))

(defun point-on (points part)
  "The point after PART, 0 to 1, of the way along POINTS."
  (let ((left (* part (line-length points))))
    (loop for (from to) on points
          while to
          do (let ((leg (leg from to)))
               (when (and (<= left leg) (plusp leg))
                 (return (mapcar (lambda (a b) (+ a (* (/ left leg) (- b a)))) from to)))
               (decf left leg))
          finally (return (first (last points))))))

(defconstant +samples+ 60)

(defun heights (points)
  "The height in metres at +SAMPLES+ equal steps and at the start."
  (loop for i from 0 to +samples+
        collect (apply #'height-at (point-on points (/ i +samples+)))))

(defun climb (points)
  "The metres that go up along POINTS."
  (round (loop for (low high) on (heights points)
               while high sum (max 0 (- high low)))))

;;; ---- colours and shapes ----

(defun color (hex &optional (alpha 1))
  (canvas:make-draw-color (ldb (byte 8 16) hex) (ldb (byte 8 8) hex) (ldb (byte 8 0) hex) alpha))

(defun fill-of (hex &optional (alpha 1)) (canvas:make-fill-paint (color hex alpha)))

(defun pen (hex width &rest options)
  (apply #'canvas:make-stroke-paint (color hex) :width width :cap :round :join :round options))

(defun units (number)
  "NUMBER to a tenth of a unit: two equal pictures are then EQUAL lists."
  (/ (round (* 10 number)) 10))

(defun disc (x y radius paint)
  (canvas:draw-oval (units (- x radius)) (units (- y radius)) (units (* 2 radius)) (units (* 2 radius))
                    paint))

(defun words (string x y size hex &rest options)
  (canvas:draw-text string x y (apply #'canvas:make-text-style
                                      :size size :color (color hex) :families "sans-serif" options)))

(defun path-through (points)
  (cons (apply #'canvas:path-move (mapcar #'units (first points)))
        (loop for point in (rest points) collect (apply #'canvas:path-line (mapcar #'units point)))))

;;; ---- the map ----

(defparameter *ground*
  (append
   (list (canvas:draw-rect 0 0 +map-width+ +map-height+ (fill-of #xe6efd8)))
   ;; a hill is three rings
   (loop for (x y height) in *hills*
         append (loop for part in '(90 62 34)
                      for radius = (* part (/ height 230) 13/10)
                      collect (disc x y (max 12 radius) (fill-of #x8a9a4e 1/5))))
   (list (canvas:draw-path (list (canvas:path-move -10 40) (canvas:path-cubic 90 60 60 130 170 130)
                                 (canvas:path-cubic 280 130 250 250 360 285))
                           (pen #x9cc9e6 16))
         (words "Harbour" 14 72 13 #x3d6b88)
         (words "Mill" 222 176 13 #x5a5a4a)
         (words "Moor top" 303 72 13 #x5a5a4a))
   (loop for (x y) in '((28 98) (44 104) (34 114) (210 196))
         collect (canvas:draw-rect x y 10 8 (fill-of #xb5654a)))))

(defun map-drawing (points at)
  "The map with the line through POINTS and, when AT is a number, the walker after that part of it."
  (append
   *ground*
   (when points
     (append
      (when (rest points)
        (list (canvas:draw-path (path-through points) (pen #xffffff 8))
              (canvas:draw-path (path-through points) (pen #xd1495b 4))))
      (list (disc (first (first points)) (second (first points)) 6 (fill-of #x2f3e46)))))
   (when (and at (rest points))
     (destructuring-bind (x y) (point-on points at)
       (let ((pulse (mod (* at 8) 1)))
         (list (disc x y (+ 8 (* 14 pulse)) (fill-of #x1f6feb (units (* 1/2 (- 1 pulse)))))
               (disc x y 8 (fill-of #xffffff))
               (disc x y 6 (fill-of #x1f6feb))))))))

;;; ---- the profile ----

(defun profile-drawing (points at)
  (let ((base (- +profile-height+ 10)))
    (if (null (rest points))
        (list (canvas:draw-rect 0 0 +map-width+ +profile-height+ (fill-of #xf3f4f1))
              (words "Draw a line on the map" 12 12 13 #x6b7280))
        (flet ((place (i height) (list (* +map-width+ (/ i +samples+)) (- base (* height 3/10)))))
          (let ((line (loop for height in (heights points) for i from 0 collect (place i height)))
                (walked (* +map-width+ (or at 0))))
            (append
             (list (canvas:draw-rect 0 0 +map-width+ +profile-height+ (fill-of #xf3f4f1))
                   (canvas:draw-path (append (path-through line)
                                             (list (canvas:path-line +map-width+ +profile-height+)
                                                   (canvas:path-line 0 +profile-height+)
                                                   (canvas:path-close)))
                                     (fill-of #xc9d6b0)))
             (when at
               (list (canvas:draw-save)
                     (canvas:draw-clip-rect 0 0 (units walked) +profile-height+)
                     (canvas:draw-path (append (path-through line)
                                               (list (canvas:path-line +map-width+ +profile-height+)
                                                     (canvas:path-line 0 +profile-height+)
                                                     (canvas:path-close)))
                                       (fill-of #x8fb573))
                     (canvas:draw-restore)))
             (list (canvas:draw-path (path-through line) (pen #x55702f 2)))
             (when at
               (list (canvas:draw-line (units walked) 0 (units walked) +profile-height+
                                       (pen #x1f6feb 2))))))))))
