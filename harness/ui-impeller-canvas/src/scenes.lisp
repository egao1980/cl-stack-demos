(in-package #:harness-demos-ui-impeller-canvas)

;;;; The scenes of the video. Each is a function of the measurer and the time in seconds
;;;; since the scene began that answers draw operations for a picture of 800 by 600.

(defconstant +width+ 800)
(defconstant +height+ 600)
(defconstant +scene-seconds+ 4)

;;; Shapes --------------------------------------------------------------------

(defun caps-panel (time)
  (loop with end = (swing time 4 110 180)
        for cap in '(:butt :round :square)
        for y from 40 by 50
        collect (canvas:draw-line 50 y end y (stroke (color :accent) 20 :cap cap))
        collect (canvas:draw-line 50 y end y (stroke (color :accent-fg) 1))))

(defun dashes-panel (time)
  (list (canvas:draw-line 24 40 208 40 (stroke (color :fg) 4 :dashes '(20 10)
                                                             :dash-offset (* -40 time)))
        (canvas:draw-line 24 70 208 70 (stroke (color :error) 8 :dashes '(1 15) :cap :round
                                                                :dash-offset (* 40 time)))
        (at 116 130 (* 60 time)
            (canvas:draw-line -45 0 45 0 (stroke (color :ok) 6 :dashes '(18 6 4 6)
                                                               :dash-offset (* -40 time))))))

(defun joins-panel (time)
  (loop with peak = (swing time 4 6 36)
        for join in '(:miter :round :bevel)
        for y from 62 by 50
        collect (canvas:draw-path (list (canvas:path-move 40 y)
                                        (canvas:path-line 78 (- y peak))
                                        (canvas:path-line 116 y)
                                        (canvas:path-line 154 (- y peak))
                                        (canvas:path-line 192 y))
                                  (stroke (color :accent) 18 :join join :miter-limit 8))))

(defun shapes-scene (measurer time)
  (declare (ignore measurer))
  (let ((round (swing time 2 0 40))
        (wide (swing time 3 60 170)))
    (list
     (panel 0 0 1 "rect, turning"
            (at 116 96 (* 90 time) (canvas:draw-rect -55 -35 110 70 (color :accent))))
     (panel 1 0 1 "rounded rect, two radii"
            (canvas:draw-rounded-rect 46 46 140 100 (list round 8 round 8) (color :ok)))
     (panel 2 0 1 "oval, filled and stroked"
            (canvas:draw-oval (- 116 (/ wide 2)) (- 96 (/ (- 220 wide) 4))
                              wide (/ (- 220 wide) 2) (color :warn))
            (canvas:draw-oval 26 16 180 160 (stroke (color :line-strong) 2)))
     (panel 0 1 1 "butt, round and square caps" (caps-panel time))
     (panel 1 1 1 "dashed lines" (dashes-panel time))
     (panel 2 1 1 "miter, round and bevel joins" (joins-panel time)))))

;;; Paths ---------------------------------------------------------------------

(defun curve-panel (time)
  "A cubic curve and a quadratic one with their control points."
  (let ((y1 (swing time 4 20 170))
        (y2 (swing time 4 170 20))
        (x3 (swing time 3 300 460)))
    (flet ((handle (x0 y0 x1 y1)
             (list (canvas:draw-line x0 y0 x1 y1 (stroke (color :muted) 1))
                   (canvas:draw-oval (- x1 5) (- y1 5) 10 10 (color :error)))))
      (list (handle 30 95 110 y1)
            (handle 250 95 170 y2)
            (handle 290 150 x3 20)
            (handle 460 150 x3 20)
            (canvas:draw-path (list (canvas:path-move 30 95)
                                    (canvas:path-cubic 110 y1 170 y2 250 95))
                              (stroke (color :accent) 6 :cap :round))
            (canvas:draw-path (list (canvas:path-move 290 150) (canvas:path-quad x3 20 460 150))
                              (stroke (color :ok) 6 :cap :round))))))

(defun paths-scene (measurer time)
  (declare (ignore measurer))
  (list
   (panel 0 0 2 "a cubic and a quadratic curve with their control points" (curve-panel time))
   (panel 2 0 1 "an arc closed to a slice"
          (at 116 96 (* 45 time)
              (canvas:draw-path (list (canvas:path-move 0 0)
                                      (canvas:path-arc -75 -75 150 150 0 (swing time 4 30 330))
                                      (canvas:path-close))
                                (color :warn))))
   (panel 0 1 1 "star, fill rule nonzero"
          (at 116 98 (* 30 time) (canvas:draw-path (star 85) (color :accent))))
   (panel 1 1 1 "star, fill rule evenodd"
          (at 116 98 (* 30 time)
              (canvas:draw-path (star 85) (color :accent) :fill-rule :evenodd)))
   (panel 2 1 1 "star, stroked"
          (at 116 98 (* -30 time)
              (canvas:draw-path (star 80) (stroke (color :accent) 5 :join :round))))))

;;; Clips ---------------------------------------------------------------------

(defun clipped (width clips)
  "Stripes seen faintly, and in full inside CLIPS, operations that set the clip."
  (list (saved (canvas:draw-translate 16 16) (stripes (- width 32) 160 1/8))
        (saved clips (canvas:draw-translate 16 16) (stripes (- width 32) 160 1))))

(defun clips-scene (measurer time)
  (declare (ignore measurer))
  (let ((x (swing time 4 16 120))
        (y (swing time 3 16 90)))
    (list
     (panel 0 0 1 "clip to a rect" (clipped 232 (canvas:draw-clip-rect x y 96 86)))
     (panel 1 0 1 "clip to a rounded rect"
            (clipped 232 (canvas:draw-clip-rounded-rect x y 96 86 (swing time 2 4 43))))
     (panel 2 0 1 "clip to a turning path"
            (clipped 232 (list (canvas:draw-translate 116 98) (canvas:draw-rotate (* 45 time))
                               (canvas:draw-clip-path (star 85))
                               (canvas:draw-rotate (* -45 time))
                               (canvas:draw-translate -116 -98))))
     (panel 0 1 2 "two clips: what is seen is their intersection"
            (clipped 484 (list (canvas:draw-clip-rect 90 30 300 130)
                               (canvas:draw-clip-rounded-rect (swing time 4 20 300) 16
                                                              160 160 80)))
            (canvas:draw-rect 90 30 300 130 (stroke (color :fg) 1))
            (canvas:draw-oval (swing time 4 20 300) 16 160 160 (stroke (color :fg) 1)))
     (panel 2 1 1 "clip to a path, evenodd"
            (clipped 232 (list (canvas:draw-translate 116 98) (canvas:draw-rotate (* -45 time))
                               (canvas:draw-clip-path (star 85) :fill-rule :evenodd)
                               (canvas:draw-rotate (* 45 time))
                               (canvas:draw-translate -116 -98)))))))

;;; Gradients, shadow, blur ---------------------------------------------------

(defun turning-gradient (time radius stops)
  "A linear gradient across the origin, RADIUS to either side, turning."
  (multiple-value-bind (x y) (on-circle 0 0 radius (* 90 time))
    (canvas:make-linear-gradient (- x) (- y) x y stops)))

(defun gradients-scene (measurer time)
  (declare (ignore measurer))
  (let ((accent (color :accent)) (warm (palette 0)) (red (color :error)) (clear (color :ok 0))
        (lift (swing time 4 2 24)))
    (multiple-value-bind (x y) (on-circle 116 96 40 (* 120 time))
      (list
       (panel 0 0 1 "linear gradient, turning"
              (at 116 96 0
                  (canvas:draw-rounded-rect -84 -76 168 152 12
                                            (canvas:make-fill-paint
                                             (turning-gradient time 80 `((0 ,accent) (1 ,warm)))))))
       (panel 1 0 1 "a stop on the move"
              (canvas:draw-rounded-rect
               32 20 168 152 12
               (canvas:make-linear-gradient 32 0 200 0 `((0 ,accent) (,(swing time 4 1/10 9/10) ,red)
                                                         (1 ,warm)))))
       (panel 2 0 1 "radial gradient"
              (canvas:draw-oval 36 16 160 160
                                (canvas:make-radial-gradient
                                 x y 100 `((0 ,(color :bg)) (1/3 ,warm) (1 ,red)))))
       (panel 0 1 1 "a shadow as the card rises"
              (let ((card (canvas:draw-rounded-rect 46 (- 60 (/ lift 2)) 140 80 12 (color :raised))))
                (list (canvas:draw-shadow card (color :shade 1/3) :blur (/ lift 2) :dy lift)
                      card
                      (canvas:draw-rounded-rect 46 (- 60 (/ lift 2)) 140 80 12
                                                (stroke (color :line) 1)))))
       (panel 1 1 1 "a blurred star"
              (at 116 96 (* 30 time)
                  (canvas:draw-path (star 75) (canvas:make-fill-paint accent
                                                                      :blur (swing time 2 0 10)))))
       (panel 2 1 1 "a gradient on a stroke"
              (at 116 96 0
                  (canvas:draw-rounded-rect -76 -66 152 132 30
                                            (stroke (turning-gradient time 80
                                                                      `((0 ,(color :ok)) (1 ,clear)))
                                                    14))))))))

;;; Layers and images ---------------------------------------------------------

(defun three-ovals (time alpha)
  (loop for index below 3
        collect (multiple-value-bind (x y) (on-circle 116 96 30 (+ (* 60 time) (* 120 index)))
                  (canvas:draw-oval (- x 45) (- y 45) 90 90 (palette (+ 1 index) alpha)))))

(defun checks (x y width height)
  "The grey squares behind a picture that has an alpha channel."
  (loop for row below (floor height 16)
        nconc (loop for column below (floor width 16)
                    when (oddp (+ row column))
                      collect (canvas:draw-rect (+ x (* column 16)) (+ y (* row 16)) 16 16
                                                (color :line)))))

(defun layers-scene (measurer time)
  (declare (ignore measurer))
  (let ((left (round (swing time 4 0 48)))
        (top (round (swing time 4 0 36))))
    (list
     (panel 0 0 1 "each oval at one half" (three-ovals time 1/2))
     (panel 1 0 1 "one layer at one half"
            (canvas:draw-layer 1/2) (three-ovals time 1) (canvas:draw-restore))
     (panel 2 0 1 "a layer coming and going"
            (canvas:draw-layer (swing time 2 1 0)) (three-ovals time 1) (canvas:draw-restore))
     (panel 0 1 1 "an image, 96 by 72"
            (canvas:draw-image *landscape* 20 24 192 144)
            (canvas:draw-rect (+ 20 (* 2 left)) (+ 24 (* 2 top)) 96 72 (stroke (color :error) 2)))
     (panel 1 1 1 "its part in the red frame"
            (canvas:draw-image *landscape* 20 24 192 144 :source-rect (list left top 48 36)))
     (panel 2 1 1 "an image with alpha"
            (checks 20 16 192 160)
            (at 116 96 (* 45 time) (canvas:draw-image *badge* -72 -72 144 144))))))

;;; Text and its boxes --------------------------------------------------------

(defparameter *scripts*
  '(("Latin" "Hello, Lisp!")
    ("Cyrillic" "Привет, мир!")
    ("CJK" "日本語 中文 한국어")
    ("Arabic" "مرحبا بالعالم")
    ("Emoji" "a👩‍👩‍👧b🇯🇵c👍🏽d😀"))
  "A name and a text a script.")

(defun script-row (measurer name text y time)
  (canvas:with-text-layout (layout measurer text (style 36))
    (let* ((x 140)
           (index (mod (floor (* 5 time)) (1+ (length text))))
           (direction (nth-value 1 (canvas:text-index-box layout index))))
      (list (caption name 32 (+ y 14) 100 :align :start)
            (loop for (left top width height) in (cluster-boxes layout)
                  for even = t then (not even)
                  for box = (list (+ x left) (+ y top) width height)
                  collect (apply #'canvas:draw-rect
                                 (append box (list (if even (color :accent-soft) (color :hover)))))
                  collect (apply #'canvas:draw-rect
                                 (append box (list (stroke (color :accent 1/2) 1)))))
            (canvas:draw-text text x y (style 36))
            (caret layout index x y)
            (caption (format nil "index ~d, ~(~a~)" index direction) 600 (+ y 14) 168
                     :align :end)))))

(defun scripts-scene (measurer time)
  (list (loop for (name text) in *scripts*
              for y from 100 by 84
              collect (script-row measurer name text y time))
        (caption "A box is a cluster: the family is five characters of the string and one box."
                 32 528 736)))

;;; A paragraph wrapped again -------------------------------------------------

(defparameter *paragraph*
  "A draw list is plain data, so a program can build it, compare it, print it and send it. Текст переносится заново в каждом кадре, 日本語の文章も折り返されます, and the boxes come from the same paragraph that is drawn: 👍🏽 stays whole.")

(defun paragraph-scene (measurer time)
  (let ((width (round (swing time 4 720 300)))
        (x 32) (y 104))
    (canvas:with-text-layout (layout measurer *paragraph* (style 22) width)
      (let ((lines (canvas:text-layout-lines layout)))
        (list
         (loop for line in lines
               for left = (+ x (getf line :x))
               for baseline = (+ y (getf line :baseline))
               collect (canvas:draw-rect left (+ y (getf line :y) 1)
                                         (getf line :width) (- (getf line :height) 2)
                                         (color :accent-soft))
               collect (canvas:draw-line left baseline (+ left (getf line :width)) baseline
                                         (stroke (color :accent 1/2) 1)))
         (canvas:draw-text *paragraph* x y (style 22) :width width)
         (caret layout (mod (floor (* 40 time)) (length *paragraph*)) x y)
         (canvas:draw-line (+ x width) 96 (+ x width) 520 (stroke (color :line-strong) 2))
         (caption (format nil "wrap width ~d, ~d lines, ~d high" width (length lines)
                          (round (canvas:text-layout-height layout)))
                  32 528 736))))))

;;; Charts --------------------------------------------------------------------

(defun exact (number)
  "NUMBER to a hundredth, as a rational."
  (/ (round (* 100 number)) 100))

(defun line-chart (time)
  (flet ((wave (phase height)
           (loop for x from 0 to 24
                 collect (cons x (exact (+ 50 (* height (sin (+ phase (* 1.5 time) (/ x 4.0))))))))))
    (canvas:make-chart :line :title "Load by the hour" :width 736 :height 240
                             :x-axis (canvas:make-axis :min 0 :max 24)
                             :y-axis (canvas:make-axis :min 0 :max 100)
                             :series (list (canvas:make-series "requests" (wave 0 35) :mark :area)
                                           (canvas:make-series "errors" (wave 2 15) :mark :step)))))

(defun bar-chart (time)
  (flet ((bars (phase)
           (loop for day in '("Mon" "Tue" "Wed" "Thu" "Fri" "Sat" "Sun")
                 for index from 0
                 collect (cons day (exact (+ 5 (* 4 (sin (+ phase index (* 2 time))))))))))
    (canvas:make-chart :bar :width 736 :height 210
                            :y-axis (canvas:make-axis :min 0 :max 10)
                            :series (list (canvas:make-series "builds" (bars 0))
                                          (canvas:make-series "releases" (bars 2))))))

(defun charts-scene (measurer time)
  (loop for (chart y) in `((,(line-chart time) 92) (,(bar-chart time) 336))
        collect (saved (canvas:draw-translate 32 y)
                       (canvas:chart-draw-list chart :measurer measurer :scheme *scheme*))))

;;; The pictures --------------------------------------------------------------

(defparameter *scenes*
  '((shapes-scene "Shapes" "rects, ovals and lines; caps, dashes and joins")
    (paths-scene "Paths" "curves, an arc, and the two fill rules")
    (clips-scene "Clips" "a rect, a rounded rect, a path, and two at once")
    (gradients-scene "Gradients, shadow and blur" "the paint moves, the shape stays")
    (layers-scene "Layers and images" "a group made translucent as one picture; images made in Lisp")
    (scripts-scene "Text and its measured boxes" "the caret walks by string index")
    (paragraph-scene "A paragraph wrapped for each frame" "lines, baselines and the caret are measured")
    (charts-scene "Charts" "chart-draw-list, in the theme's light and dark schemes"))
  "The function, the title and the subtitle of each scene.")

(defun scene-count () (length *scenes*))

(defun scene-scheme (function time)
  "The charts turn dark halfway through."
  (if (and (eq function 'charts-scene) (>= time (/ +scene-seconds+ 2))) :dark :light))

(defun scene-draw-list (measurer number time)
  "The picture of scene NUMBER, from 0, at TIME seconds after its start."
  (destructuring-bind (function title subtitle) (nth number *scenes*)
    (let ((*scheme* (scene-scheme function time))
          (done (/ (+ number (/ time +scene-seconds+)) (scene-count))))
      (canvas:make-draw-list
       (canvas:draw-rect 0 0 +width+ +height+ (color :bg))
       (canvas:draw-text title 32 16 (style 26 :weight 600))
       (canvas:draw-text subtitle 32 54 (style 16 :color (color :muted)))
       (caption (format nil "~d of ~d" (1+ number) (scene-count)) 600 22 168 :align :end)
       (funcall function measurer time)
       (canvas:draw-rect 32 574 736 4 (color :line))
       (canvas:draw-rect 32 574 (round (* 736 done)) 4 (color :accent))))))

(defun contact-sheet (measurer time)
  "Every scene at TIME, half as large, in two columns: 800 by 1200. A draw list is a list, so
pictures are put together by putting lists together."
  (canvas:make-draw-list
   (loop for number below (scene-count)
         collect (multiple-value-bind (row column) (floor number 2)
                   (saved (canvas:draw-translate (* column 400) (* row 300))
                          (canvas:draw-scale 1/2)
                          (canvas:draw-clip-rect 0 0 +width+ +height+)
                          (scene-draw-list measurer number time))))))
