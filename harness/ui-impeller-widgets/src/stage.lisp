(in-package #:harness-demos-ui-impeller-widgets)

;;; Bookkeeping ------------------------------------------------------------------

(defvar *checks* 0 "Results compared with what they should be.")
(defvar *mismatches* 0 "Results that were not what they should be.")

(defun out (control &rest arguments)
  (format t "~&~?~%" control arguments)
  (finish-output))

(defun banner (title)
  (out "~%== ~a ==" title))

(defun check (true label)
  "Count one self-check; print it only when it fails. Returns TRUE."
  (incf *checks*)
  (unless true
    (incf *mismatches*)
    (out "  MISMATCH: ~a" label))
  true)

(defun stop-on-mismatch ()
  (unless (zerop *mismatches*)
    (error "~d of ~d checks failed." *mismatches* *checks*)))

;;; The film: frames read back from the window, each written N times --------------

(defconstant +frames-per-second+ 30)

(defclass film ()
  ((stream :initarg :stream :reader film-stream)
   (size :initform nil :accessor film-size :documentation "(WIDTH HEIGHT) of the first picture.")
   (frames :initform 0 :accessor film-frames))
  (:documentation "Where pictures go, as raw RGBA octets."))

(defvar *film* nil "The FILM being made, or NIL: the same script without pictures.")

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

(defun draw-arrow (octets width height x y size pressed-p)
  "Draw *ARROW* with its tip at X, Y, each of its cells SIZE pixels wide."
  (loop for row in *arrow* for j from 0
        do (loop for cell across row for i from 0
                 for shade = (case cell (#\# 20) (#\o (if pressed-p 150 255)))
                 when shade
                   do (dotimes (dy size)
                        (dotimes (dx size)
                          (let ((px (+ x (* i size) dx)) (py (+ y (* j size) dy)))
                            (when (and (< -1 px width) (< -1 py height))
                              (let ((at (* 4 (+ px (* py width)))))
                                (setf (aref octets at) shade
                                      (aref octets (+ at 1)) (if pressed-p (min 255 (+ shade 50)) shade)
                                      (aref octets (+ at 2)) (if pressed-p 255 shade)
                                      (aref octets (+ at 3)) 255)))))))))

;;; A stage: one program in one hidden window, driven by the script ----------------

(defconstant +width+ 960)
(defconstant +height+ 640)

(defclass stage ()
  ((backend :initarg :backend :reader stage-backend)
   (run :initarg :run :reader stage-run)
   (picture :initform nil :accessor stage-picture :documentation "The last frame.")
   (pointer :initform nil :accessor stage-pointer :documentation "(X Y) in units, or NIL.")
   (pressed :initform nil :accessor stage-pressed-p)))

(defclass visit ()
  ((seconds :initform nil :accessor visit-seconds :documentation "What the visitor asked to see.")
   (seen :initform (bt:make-semaphore) :reader visit-seen))
  (:documentation "Another thread at work on the run of a stage."))

(defun settle (stage)
  "Batches of the run, its input and its frames, until there is nothing left to do."
  (let ((run (stage-run stage)))
    (loop repeat 200
          while (ui:ui-run-live-p run)
          while (or (plusp (ui:ui-run-step run))
                    (ui:backend-wait (stage-backend stage) run 0)))))

(defun shoot (stage &optional (frames 1))
  "Append the last picture of STAGE to the film, FRAMES times."
  (settle stage)
  (when *film*
    (let* ((picture (stage-picture stage))
           (width (image:image-width picture))
           (height (image:image-height picture))
           (octets (copy-seq (image:image-pixels picture)))
           (scale (/ width +width+)))
      (unless (film-size *film*) (setf (film-size *film*) (list width height)))
      (unless (equal (film-size *film*) (list width height))
        (error "A picture of ~d by ~d in a film of ~s." width height (film-size *film*)))
      (when (stage-pointer stage)
        (destructuring-bind (x y) (stage-pointer stage)
          (draw-arrow octets width height (round (* x scale)) (round (* y scale))
                      (max 1 (round scale)) (stage-pressed-p stage))))
      (dotimes (i frames)
        (write-sequence octets (film-stream *film*)))
      (incf (film-frames *film*) frames))))

(defun pause (stage seconds)
  "Time to look, in the film only."
  (shoot stage (max 1 (round (* seconds +frames-per-second+)))))

(defun call-with-stage (function program &key (scheme :light) images name (agent-access :act))
  "FUNCTION on a STAGE that shows PROGRAM in a window that stays hidden. This thread is the UI
thread: it makes the turns itself, so that the film has a frame for every step."
  (let* ((stage nil)
         (backend (backend:make-impeller-backend
                   :visible nil :width +width+ :height +height+ :scheme scheme :images images
                   :frame-hook
                   (lambda (run)
                     (when (and *film* stage)
                       (setf (stage-picture stage)
                             (ui:ui-capture (core:rendered-window run) :run run))))))
         (run (ui:make-ui-run program backend :agent-access agent-access :name name)))
    (setf stage (make-instance 'stage :backend backend :run run))
    (unwind-protect
         (progn (ui:ui-run-start run)
           (core:rendered-input run '(:window-focus :focused t))
           (settle stage)
           (funcall function stage))
      (when (ui:ui-run-live-p run)
        (ui:ui-stop run)
        (ui:ui-run-step run))
      (ui:backend-stop backend))))

(defmacro with-stage ((stage program &rest options) &body body)
  `(call-with-stage (lambda (,stage) ,@body) ,program ,@options))

;;; What a person does, as the events a window gets --------------------------------

(defun input (stage &rest event)
  (core:rendered-input (stage-run stage) event)
  (settle stage))

(defun middle (stage key-path &optional (part :self) index)
  "(X Y), the middle of what is seen of a node, or of its PART."
  (let ((run (stage-run stage)))
    (destructuring-bind (x y width height)
        (or (if (eq part :self)
                (core:rendered-visible-rectangle run key-path)
                (core:rendered-rectangle run key-path part index))
            (error "~s, part ~s ~@[~d ~]does not show." key-path part index))
      (list (+ x (/ width 2)) (+ y (/ height 2))))))

(defun glide (stage target &optional (seconds 0.5))
  "Move the pointer to TARGET, (X Y), slower at both ends."
  (destructuring-bind (from-x from-y) (or (stage-pointer stage) (list (/ +width+ 2) +height+))
    (destructuring-bind (to-x to-y) target
      (loop with steps = (max 1 (round (* seconds +frames-per-second+)))
            for i from 1 to steps
            for part = (/ (- 1 (cos (* pi (/ i steps)))) 2)
            for x = (if (= i steps) to-x (+ from-x (* part (- to-x from-x))))
            for y = (if (= i steps) to-y (+ from-y (* part (- to-y from-y))))
            do (setf (stage-pointer stage) (list x y))
               (input stage :pointer-move :x x :y y)
               (shoot stage)))))

(defun press (stage &rest modifiers)
  (destructuring-bind (x y) (stage-pointer stage)
    (setf (stage-pressed-p stage) t)
    (input stage :pointer-down :x x :y y :button :left :modifiers modifiers)
    (shoot stage 4)))

(defun release (stage &rest modifiers)
  (destructuring-bind (x y) (stage-pointer stage)
    (setf (stage-pressed-p stage) nil)
    (input stage :pointer-up :x x :y y :button :left :modifiers modifiers)
    (shoot stage 4)))

(defun click (stage key-path &key (part :self) index modifiers (seconds 0.5))
  (glide stage (middle stage key-path part index) seconds)
  (apply #'press stage modifiers)
  (apply #'release stage modifiers))

(defun drag (stage from to &optional (seconds 1))
  "Press at FROM, move to TO, let go."
  (glide stage from)
  (press stage)
  (glide stage to seconds)
  (release stage))

(defun wheel (stage key-path turns)
  "The wheel over a node: TURNS thirds of a notch, 20 units each."
  (glide stage (middle stage key-path))
  (destructuring-bind (x y) (stage-pointer stage)
    (dotimes (i turns)
      (input stage :wheel :x x :y y :dy 20)
      (shoot stage 2))))

(defun key (stage chord &optional (seconds 0.3))
  (input stage :key :chord chord)
  (pause stage seconds))

(defun hover-until-tooltip (stage key-path text)
  "Rest on a node for as long as its tooltip, TEXT, needs, on the real clock."
  (let ((run (stage-run stage)))
    (flet ((shown-p ()
             (search text (prin1-to-string (core:rendered-draw-list run)))))
      (glide stage (middle stage key-path))
      (check (equal (core:rendered-hover run) key-path) "the pointer is over the node")
      (check (not (shown-p)) "no tooltip at once")
      (shoot stage 8)
      (sleep 0.7)
      (pause stage 0.7)
      (check (shown-p) "the tooltip is in the picture"))))

;;; What the script reads -----------------------------------------------------------

(defun prop (stage key-path name)
  "The prop NAME of a mounted node, as anybody may read it on any backend."
  (getf (ui:ui-node-props key-path :run (stage-run stage)) name))

(defun mounted-p (stage key-path)
  (and (ui:ui-handle (stage-run stage) key-path) t))
