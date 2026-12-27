(in-package #:harness-demos-ui-impeller-windows)

;;; The stage: the club's run with its two hidden windows, driven by the script on this thread, and
;;; the pictures of the film, in which the two windows stand side by side.

(defconstant +frames-per-second+ 30)
(defconstant +film-width+ 1200)
(defconstant +film-height+ 728)
(defconstant +strip-height+ 34)
(defconstant +panel-height+ 142)

(defparameter *places* '(("routes" 12 34) ("map" 664 34))
  "(WINDOW X Y), the upper left corner of each window's picture on the film, in units.")

(defclass own-clock-backend (backend:impeller-backend)
  ((now :initform 0 :accessor stage-clock))
  (:documentation "The backend with a clock that the script moves, a thirtieth of a second for each
picture: what the program does by itself is then the same in every run."))

(defmethod ui:backend-clock ((backend own-clock-backend)) (stage-clock backend))

(defclass stage ()
  ((backend :initarg :backend :reader stage-backend)
   (run :initarg :run :reader stage-run)
   (pictures :initform (make-hash-table :test #'equal) :reader stage-pictures
             :documentation "The last frame of each window, by the window's key.")
   (pointer :initform (list 600 640) :accessor stage-pointer :documentation "(X Y) on the film.")
   (hovered :initform nil :accessor stage-hovered :documentation "The window under the pointer.")
   (pressed-p :initform nil :accessor stage-pressed-p)
   (carried-p :initform nil :accessor stage-carried-p
              :documentation "Whether something from the desktop hangs on the pointer.")
   (caption :initform '("" "") :accessor stage-caption :documentation "(TITLE TEXT).")
   (chosen :initform nil :accessor stage-chosen :documentation "The path of the tray's entry that is chosen now.")
   (outline :initform nil :accessor stage-outline :documentation "(WINDOW (X Y WIDTH HEIGHT)).")))

(defun stage-model (stage) (ui:ui-model (stage-run stage)))

(defun window-width (stage key)
  (core:with-rendered-window ((stage-run stage) (list key))
    (third (core:rendered-rectangle (stage-run stage) (list key)))))

;;; ---- the film ----

(deftype octets () '(simple-array (unsigned-byte 8) (*)))

(defclass film ()
  ((stream :initarg :stream :initform nil :reader film-stream
           :documentation "Where raw RGBA octets go. NIL: it is only noted which panels are needed.")
   (panels :initarg :panels :initform '() :accessor film-panels
           :documentation "(STATE . IMAGE) for each PANEL-STATE there is.")
   (size :initform nil :accessor film-size :documentation "(WIDTH HEIGHT) in pixels.")
   (ground :initform nil :accessor film-ground :documentation "An empty picture.")
   (frames :initform 0 :accessor film-frames)))

(defvar *film* nil "The FILM being made, or NIL: the same script without pictures.")

(defun panel-state (stage)
  "All that the film shows beside the two windows, as data."
  (list :caption (stage-caption stage) :chosen (stage-chosen stage)
        :trays (core:rendered-trays (stage-run stage)) :width (window-width stage "routes")))

(defun put-picture (octets width height image x y &optional (top 0) (rows (image:image-height image)))
  "Put ROWS rows of IMAGE, from row TOP on, into the RGBA picture OCTETS at X, Y."
  (declare (type octets octets) (type fixnum width height x y top rows))
  (let ((pixels (image:image-pixels image)) (columns (image:image-width image)))
    (declare (type octets pixels) (type fixnum columns))
    (unless (and (<= 0 x (+ x columns) width) (<= 0 y (+ y rows) height))
      (error "A picture of ~d by ~d at ~d, ~d does not fit into ~d by ~d." columns rows x y width height))
    (dotimes (row rows)
      (replace octets pixels :start1 (* 4 (+ x (* width (+ y row))))
                             :start2 (* 4 columns (+ top row)) :end2 (* 4 columns (+ top row 1))))))

(defun put-box (octets width height x y box-width box-height color)
  "Fill a rectangle in OCTETS, cut at its edges. COLOR is #xRRGGBB."
  (declare (type octets octets))
  (loop for row from (max 0 y) below (min height (+ y box-height))
        do (loop for column from (max 0 x) below (min width (+ x box-width))
                 for at = (* 4 (+ column (* row width)))
                 do (setf (aref octets at) (ldb (byte 8 16) color)
                          (aref octets (+ at 1)) (ldb (byte 8 8) color)
                          (aref octets (+ at 2)) (ldb (byte 8 0) color)
                          (aref octets (+ at 3)) 255))))

(defparameter *arrow*
  '("#           "
    "##          "
    "#o#         "
    "#oo#        "
    "#ooo#       "
    "#oooo#      "
    "#ooooo#     "
    "#oooooo#    "
    "#ooooooo#   "
    "#oooooooo#  "
    "#ooooooooo# "
    "#oooooo#####"
    "#ooo#oo#    "
    "#oo##oo#    "
    "#o#  #oo#   "
    "##   #oo#   "
    "      #oo#  "
    "      #oo#  "
    "       ##   ")
  "The pointer that is drawn into the film; the real one is somewhere else.")

(defun put-arrow (octets width height x y size pressed-p)
  "Draw *ARROW* with its tip at X, Y, each of its cells SIZE pixels wide."
  (loop for row in *arrow* for j from 0
        do (loop for cell across row for i from 0
                 unless (char= cell #\Space)
                   do (put-box octets width height (+ x (* i size)) (+ y (* j size)) size size
                               (cond ((char= cell #\#) #x141414) (pressed-p #x4c8dff) (t #xffffff))))))

(defun put-sheet (octets width height x y size)
  "The thing from the desktop, a sheet of paper below the pointer."
  (flet ((box (dx dy w h color)
           (put-box octets width height (+ x (* size dx)) (+ y (* size dy)) (* size w) (* size h) color)))
    (box 10 16 24 30 #x5b6472)
    (box 11 17 22 28 #xffffff)
    (loop for line below 4 do (box 14 (+ 22 (* 5 line)) (if (= line 3) 9 16) 2 #x9aa4b2))))

(defun put-outline (octets width height rectangle size)
  "A frame of three units around RECTANGLE, pixels."
  (destructuring-bind (x y w h) rectangle
    (let ((thick (* 3 size)) (color #xe8590c))
      (put-box octets width height x y w thick color)
      (put-box octets width height x (- (+ y h) thick) w thick color)
      (put-box octets width height x y thick h color)
      (put-box octets width height (- (+ x w) thick) y thick h color))))

(defun picture-of (stage key)
  (or (gethash key (stage-pictures stage)) (error "There is no frame of the window ~s." key)))

(defun empty-picture (width height)
  (let ((octets (make-array (* 4 width height) :element-type '(unsigned-byte 8))))
    (put-box octets width height 0 0 width height #x232b36)
    octets))

(defun film-picture (stage)
  "The picture of the film as STAGE stands: octets, width and height."
  (let* ((scale (core:rendered-backend-scale (stage-backend stage)))
         (width (round (* +film-width+ scale)))
         (height (round (* +film-height+ scale)))
         (cell (max 1 (round scale)))
         (panel (or (cdr (assoc (panel-state stage) (film-panels *film*) :test #'equal))
                    (error "The script did not go as when the panels were noted.")))
         (strip (round (* +strip-height+ scale)))
         (octets (copy-seq (or (film-ground *film*)
                               (setf (film-size *film*) (list width height)
                                     (film-ground *film*) (empty-picture width height))))))
    (flet ((pixels (units) (round (* scale units))))
      (put-picture octets width height panel 0 0 0 strip)
      (put-picture octets width height panel 0 (- height (- (image:image-height panel) strip)) strip
                   (- (image:image-height panel) strip))
      (loop for (key x y) in *places*
            do (put-picture octets width height (picture-of stage key) (pixels x) (pixels y)))
      (when (stage-outline stage)
        (destructuring-bind (key (x y w h)) (stage-outline stage)
          (destructuring-bind (left top) (rest (assoc key *places* :test #'equal))
            (put-outline octets width height
                         (mapcar #'pixels (list (+ left x) (+ top y) w h)) cell))))
      (destructuring-bind (x y) (stage-pointer stage)
        (when (stage-carried-p stage)
          (put-sheet octets width height (pixels x) (pixels y) cell))
        (put-arrow octets width height (pixels x) (pixels y) cell (stage-pressed-p stage))))
    (values octets width height)))

;;; ---- turns ----

(defun settle (stage)
  "Batches of the run, its input and its frames, until there is nothing left to do."
  (let ((run (stage-run stage)))
    (loop repeat 200
          while (ui:ui-run-live-p run)
          while (or (plusp (ui:ui-run-step run))
                    (ui:backend-wait (stage-backend stage) run 0)))))

(defun shoot (stage &optional (frames 1))
  "Let FRAMES thirtieths of a second pass, and put each on the film."
  (dotimes (i frames)
    (incf (stage-clock (stage-backend stage)) (/ +frames-per-second+))
    (settle stage)
    (cond ((null *film*))
          ((film-stream *film*)
           (write-sequence (film-picture stage) (film-stream *film*))
           (incf (film-frames *film*)))
          (t (pushnew (list (panel-state stage)) (film-panels *film*) :test #'equal)))))

(defun pause (stage seconds)
  (shoot stage (round (* seconds +frames-per-second+))))

(defun say (stage title text)
  "The caption of the film from here on."
  (setf (stage-caption stage) (list title text)))

(defun call-with-stage (function program &key rules)
  "FUNCTION on a STAGE that shows each window node of PROGRAM in a window of its own, all of them
hidden. This thread is the UI thread: it makes the turns itself. -> the values of FUNCTION."
  (let* ((stage nil)
         (backend (backend:make-impeller-backend
                   :visible nil :windows :all :scheme :light
                   :frame-hook
                   (lambda (run)
                     (when (and *film* (film-stream *film*))
                       (let ((window (core:rendered-window run)))
                         (setf (gethash (first window) (stage-pictures stage))
                               (ui:ui-capture window :run run)))))))
         (run (ui:make-ui-run program backend :agent-access :read
                                              :event-rules (or rules (ui:ui-event-rules)))))
    (change-class backend 'own-clock-backend)
    (setf stage (make-instance 'stage :backend backend :run run))
    (unwind-protect
         (progn (ui:ui-run-start run)
           (settle stage)
           (funcall function stage))
      (when (ui:ui-run-live-p run)
        (ui:ui-stop run)
        (ui:ui-run-step run))
      (ui:backend-stop backend))))

(defmacro with-stage ((stage program &rest options) &body body)
  `(call-with-stage (lambda (,stage) ,@body) ,program ,@options))
