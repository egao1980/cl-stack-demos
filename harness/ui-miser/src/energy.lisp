(in-package #:harness-demos-ui-miser)

;;;; The program: the power of a house over one day.

(defconstant +first-hour+ 6)

(defparameter *solar* #(0 0 0 0 0 0.1 0.4 1.1 2.0 3.0 3.9 4.6 4.9 4.8 4.2 3.4 2.4 1.4 0.6 0.1 0 0 0 0)
  "Kilowatts from the roof, by hour.")
(defparameter *use* #(0.4 0.3 0.3 0.3 0.4 0.5 1.2 1.6 1.1 0.8 0.7 0.9 1.5 1.2 0.8 0.7 1.0 1.9 2.8 3.1 2.4 1.7 1.0 0.6)
  "Kilowatts the house uses, by hour.")

(defun sizes ()
  "(NAME WIDTH HEIGHT) of what the program is shown at."
  '((:phone 390 844) (:tablet 820 1180)))

(defclass energy () ()
  (:documentation "The model is the hour that is shown."))

(defun reading (hour)
  "The text the program shows for HOUR."
  (format nil "~2,'0d:00, solar ~,1f kW, use ~,1f kW" hour (aref *solar* hour) (aref *use* hour)))

(defun points (values hour)
  (loop for i to hour collect (cons i (aref values i))))

(defmethod ui:ui-init ((program energy)) +first-hour+)

(defmethod ui:ui-update ((program energy) hour message)
  (ecase (first message)
    (:next (mod (1+ hour) 24))))

(defmethod ui:ui-view ((program energy) hour)
  (ui:window
   (list (ui:heading "Home energy" :key "title")
         (ui:text (reading hour) :key "reading")
         (ui:chart :line :key "day" :title "Power today, kW"
                         :series (list (canvas:make-series "Solar" (points *solar* hour) :mark :area)
                                       (canvas:make-series "Use" (points *use* hour)))
                         :x-axis (canvas:make-axis :min 0 :max 23)
                         :y-axis (canvas:make-axis :min 0 :max 5)
                         :width 350 :height 300)
         (ui:button "Next hour" :on-click '(:next) :key "next"))
   :title "Home energy" :key "main"))

(defun run-headless ()
  "Three presses of the button on the backend that shows nothing. -> the texts that were shown."
  (let ((run (headless:make-headless-ui (make-instance 'energy))))
    (flet ((settle () (loop while (plusp (headless:ui-step run))))
           (shown () (getf (ui:ui-node-props '("main" "reading") :run run) :string)))
      (settle)
      (prog1 (cons (shown)
                   (loop repeat 3
                         do (headless:ui-fire run '("main" "next") :click) (settle)
                         collect (shown)))
        (ui:ui-stop run)
        (settle)))))
