(in-package #:harness-demos-ui-impeller-canvas)

;;;; What the scenes share: the theme's colours, motion, panels, small pictures.
;;;; Everything here answers draw operations, which are plain lists; nothing draws.

;;; Colours and text styles from canvas-protocol's default theme --------------

(defvar *scheme* :light "The theme's scheme the scenes are drawn in: :LIGHT or :DARK.")

(defun faded (color alpha)
  "COLOR, a draw colour or a theme colour, at ALPHA."
  (destructuring-bind (red green blue old) (rest (canvas:ensure-draw-color color))
    (declare (ignore old))
    (canvas:make-draw-color red green blue alpha)))

(defun theme (token)
  (canvas:theme-value canvas:*default-theme* token :scheme *scheme*))

(defun color (token &optional (alpha 1))
  (faded (theme token) alpha))

(defun palette (index &optional (alpha 1))
  "The colour INDEX of the chart palette, round again after the last."
  (let ((colors canvas:*chart-palette*))
    (faded (canvas:parse-theme-color (elt colors (mod index (length colors)))) alpha)))

(defun style (size &rest options &key (color (color :fg)) (families (theme :font))
              &allow-other-keys)
  (apply #'canvas:make-text-style :size size :color color :families families options))

(defun stroke (color width &rest options)
  (apply #'canvas:make-stroke-paint color :width width options))

;;; Motion: functions of the time in seconds, so a frame depends on its number only

(defun swing (time period from to)
  "FROM at time 0, TO half a PERIOD later, and back, slowing down at both ends."
  (+ from (* (- to from) 1/2 (- 1 (cos (/ (* 2 pi time) period))))))

(defun on-circle (center-x center-y radius degrees)
  (let ((angle (* degrees (/ pi 180))))
    (values (+ center-x (* radius (cos angle)))
            (+ center-y (* radius (sin angle))))))

;;; Shapes used more than once -----------------------------------------------

(defun star (radius)
  "A five-pointed star around the origin that crosses itself: the segments of a path."
  (append (loop for point below 5
                collect (multiple-value-bind (x y) (on-circle 0 0 radius (- (* point 144) 90))
                          (if (zerop point) (canvas:path-move x y) (canvas:path-line x y))))
          (list (canvas:path-close))))

(defun stripes (width height alpha)
  "Upright stripes in the palette's colours: something to cut with a clip."
  (loop with stripe = (/ width 8)
        for index below 8
        collect (canvas:draw-rect (* index stripe) 0 stripe height (palette index alpha))))

(defun saved (&rest operations)
  "OPERATIONS between a save and a restore."
  (list (canvas:draw-save) operations (canvas:draw-restore)))

(defun at (x y degrees &rest operations)
  "OPERATIONS with their origin at X, Y, turned by DEGREES."
  (saved (canvas:draw-translate x y) (canvas:draw-rotate degrees) operations))

(defun caption (text x y width &key (size 15) (color (color :muted)) (align :center))
  (canvas:draw-text text x y (style size :color color :align align) :width width))

(defconstant +panel-height+ 216)

(defun panel (column row columns label &rest operations)
  "A card in the grid of three columns and two rows, COLUMNS wide, with LABEL at its foot and
OPERATIONS drawn from its top left corner."
  (let ((width (- (* columns 252) 20)))
    (saved (canvas:draw-translate (+ 32 (* column 252)) (+ 96 (* row 232)))
           (canvas:draw-rounded-rect 0 0 width +panel-height+ 12 (color :surface))
           (canvas:draw-rounded-rect 0 0 width +panel-height+ 12 (stroke (color :line) 1))
           (caption label 8 186 (- width 16))
           operations)))

;;; Images made in Lisp with image-protocol -----------------------------------

(defun make-picture (width height function)
  "An :RGBA image; FUNCTION answers the red, green, blue and alpha (reals 0 to 255) at x, y."
  (let ((octets (make-array (* width height 4) :element-type '(unsigned-byte 8))))
    (dotimes (y height)
      (dotimes (x width)
        (loop for channel in (multiple-value-list (funcall function x y))
              for index from (* 4 (+ x (* y width)))
              do (setf (aref octets index) (max 0 (min 255 (round channel)))))))
    (image:make-image :width width :height height :format :rgba :pixels octets)))

(defun landscape-pixel (x y)
  "A sky, a sun and two rows of hills, 96 by 72."
  (cond ((> y (+ 56 (* 5 (sin (/ x 9.0))))) (values 38 92 66 255))
        ((> y (+ 44 (* 8 (sin (+ 1 (/ x 15.0)))))) (values 74 142 98 255))
        ((< (+ (expt (- x 68) 2) (expt (- y 20) 2)) 81) (values 255 226 120 255))
        (t (values (+ 90 (* 3 y)) (+ 150 (* 1.5 y)) 235 255))))

(defun badge-pixel (x y)
  "Eight sectors in two colours, 64 by 64, that fade out towards the edge: the alpha channel."
  (let* ((dx (- x 31.5))
         (dy (- y 31.5))
         (alpha (- 255 (* 8 (sqrt (+ (* dx dx) (* dy dy)))))))
    (if (evenp (floor (atan dy dx) (/ pi 4)))
        (values 201 48 58 alpha)
        (values 61 99 221 alpha))))

(defvar *landscape* (make-picture 96 72 #'landscape-pixel))
(defvar *badge* (make-picture 64 64 #'badge-pixel))

;;; Measured text -------------------------------------------------------------

(defun cluster-boxes (layout)
  "The box (x y w h) of every cluster of LAYOUT that is as wide as something, in the order of
the string; the characters of one cluster answer the same box."
  (let ((boxes '()))
    (dotimes (index (length (canvas:text-layout-string layout)) (nreverse boxes))
      (let ((box (canvas:text-index-box layout index)))
        (unless (or (equal box (first boxes)) (zerop (third box)))
          (push box boxes))))))

(defun caret (layout index x y)
  "The caret before the character INDEX of LAYOUT, which is drawn at X, Y: at the left of the
character's box, or at its right when it is read from right to left."
  (destructuring-bind ((left top width height) direction)
      (multiple-value-list (canvas:text-index-box layout index))
    (canvas:draw-rect (- (+ x (if (eq direction :rtl) (+ left width) left)) 1) (+ y top)
                      3 height (color :error))))
