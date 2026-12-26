(in-package #:harness-demos-ui-impeller-text)

;;; Bookkeeping ---------------------------------------------------------------------

(defvar *checks* 0 "Results compared with what they should be.")
(defvar *mismatches* 0 "Results that were not what they should be.")
(defvar *transcript* nil "The stream of demo-output.txt, or NIL. What it gets is printed as well.")

(defun out (control &rest arguments)
  (let ((line (apply #'format nil control arguments)))
    (dolist (stream (list *standard-output* *transcript*))
      (when stream
        (write-line line stream)
        (force-output stream)))))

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

;;; The film: frames read back from the window, each written as many times as it is seen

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

;;; A stage: one program in one hidden window, driven by the calling thread ----------

(defconstant +width+ 840)
(defconstant +height+ 560)

(defclass private-host (backend:impeller-host)
  ((clipboard :initform nil :accessor private-clipboard))
  (:documentation "The window system with a clipboard of its own: what the demo cuts and copies
stays in this object, and the clipboard of the person at this machine is not touched."))

(defmethod core:host-clipboard-text ((host private-host)) (private-clipboard host))

(defmethod (setf core:host-clipboard-text) (text (host private-host))
  (setf (private-clipboard host) text))

(defclass stage ()
  ((backend :initarg :backend :reader stage-backend)
   (run :initarg :run :reader stage-run)
   (picture :initform nil :accessor stage-picture :documentation "The last frame.")
   (pointer :initform nil :accessor stage-pointer :documentation "(X Y) in units, or NIL.")
   (pressed :initform nil :accessor stage-pressed-p)))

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

(defun call-with-stage (function program &key rules name (agent-access :act))
  "FUNCTION on a STAGE that shows PROGRAM in a window that stays hidden. This thread is the UI
thread: it makes the turns itself, so that the film has a frame for every step."
  (let* ((stage nil)
         (backend (backend:make-impeller-backend
                   :visible nil :width +width+ :height +height+ :scheme :light :rules rules
                   :frame-hook
                   (lambda (run)
                     (when (and *film* stage)
                       (setf (stage-picture stage)
                             (ui:ui-capture (core:rendered-window run) :run run))))))
         (run (ui:make-ui-run program backend :agent-access agent-access :name name)))
    (change-class (core:rendered-backend-host backend) 'private-host)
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
