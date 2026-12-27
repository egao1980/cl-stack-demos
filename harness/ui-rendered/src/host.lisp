(in-package #:harness-demos-ui-rendered)

;;; A whole host for ui-backend-rendered: it draws a window as SVG text. It has no cursor, no
;;; clipboard, no input method and one window at a time, and leaves these out of what it says it
;;; does. The core has a default for each.

(defclass svg-host (core:rendered-host)
  ((redraws :initform 0 :accessor svg-host-redraws
            :documentation "How often a part of the window was asked for again."))
  (:documentation "Writes a window as SVG."))

(defmethod core:host-capabilities ((host svg-host))
  '(:redraw))

(defmethod core:host-measurer ((host svg-host))
  "The lines of an SVG text break where a fixed measurer breaks them."
  (canvas:make-fixed-measurer))

(defmethod core:host-request-redraw ((host svg-host) x y width height)
  (declare (ignore x y width height))
  (incf (svg-host-redraws host)))

(defun window-svg (run width height)
  "The window of RUN as the text of an <svg>."
  (canvas:to-html (canvas:drawing-node (core:rendered-draw-list run)
                                       :width width :height height :id "window"
                                       :backend svg:*svg-drawing-backend*)))
