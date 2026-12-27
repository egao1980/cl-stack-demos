(in-package #:harness-demos-ui-energy)

;;;; The parts of the view. Each is a function of the home's state and does no arithmetic of its own
;;;; beyond rounding.

(defun day (state) (energy:plan-day (energy:state-plan state)))
(defun time-words (state)
  (let ((step (energy:state-step state)))
    (format nil "~a to ~a" (energy:clock step) (energy:clock (1+ step)))))

;;; What flows now, in words

(defun flows (state) (picture:flows (day state) (energy:state-step state)))

(defun mark (part)
  "A small disc in the colour of PART."
  (ui:drawing-view :draw-list (canvas:make-draw-list
                               (canvas:draw-oval 1 1 12 12 (canvas:make-fill-paint
                                                            (canvas:ensure-draw-color
                                                             (canvas:parse-theme-color (picture:color part))))))
                   :width 14 :height 14 :a11y '(:hidden t) :key "mark"))

(defun flow-card (flow)
  (let ((part (picture:flow-part flow)))
    (ui:card (list (ui:stack (list (mark part) (ui:text (picture:flow-name flow) :key "name"))
                             :direction :horizontal :gap :s :key "who")
                   (ui:heading (picture:kilowatts (picture:flow-power flow)) :level 2 :key "power")
                   (ui:text (picture:flow-words flow) :key "words"))
             :key (string-downcase part))))

(defun flow-cards (state columns)
  (ui:grid (mapcar #'flow-card (flows state)) :columns columns :gap :s :key "flows"))

(defun flow-view (state width height)
  (let ((flows (flows state)))
    (ui:card (list (ui:drawing-view :draw-list (picture:flow-picture flows width height) :width width :height height
                                    :a11y (list :label (picture:picture-words flows)) :key "picture"))
             :title "Where the power goes" :key "flow")))

;;; Charts

(defun held (state reader)
  "Points for a value that holds for each hour: a line with steps, which a filled area can have too."
  (loop for hour across (day state)
        for step = (energy:hour-step hour) for value = (funcall reader hour)
        collect (cons step value) collect (cons (1+ step) value)))

(defun levels (state)
  "Points for the battery: its level at each full hour."
  (cons (cons 0 energy:+battery-start+)
        (loop for hour across (day state)
              collect (cons (1+ (energy:hour-step hour)) (energy:hour-battery hour)))))

(defun plain-series (name points color &optional (mark :line))
  (canvas:make-series name points :mark mark :markers nil :color color))

(defun now-line (state top)
  "The hour that is shown, as a line at the same place in every chart. A series has one colour for
light and dark, so it is a grey that shows on both."
  (let ((step (energy:state-step state)))
    (plain-series "Now" (list (cons step 0) (cons step top)) "#7D8491")))

(defun hours-axis ()
  (canvas:make-axis :min 0 :max energy:+hours+ :ticks '(0 6 12 18 24) :format #'energy:clock))

(defun chart-card (state key title top series width height description)
  "A card with a chart from 0 to TOP over the hours of the day. The card has the title, so that it
stands at the same place in every view; the chart has it as its name."
  (ui:card (list (ui:chart :line :key "chart" :series (append series (list (now-line state top)))
                           :description description :width width :height height
                           :x-axis (hours-axis) :y-axis (canvas:make-axis :min 0 :max top)
                           :a11y (list :label title)))
           :title title :key key))

(defun power-chart (state width height)
  (chart-card state "power" "Sun and use, kW" 8
              (list (plain-series "Roof" (held state #'energy:hour-sun) (picture:color :sun) :area)
                    (plain-series "House" (held state #'energy:hour-use) (picture:color :house))
                    (plain-series "Car" (held state #'energy:hour-car) (picture:color :car)))
              width height "Power from the roof, used by the house and taken by the car in each hour"))

(defun price-chart (state width height)
  (flet ((price-when-charging (hour) (if (plusp (energy:hour-car hour)) (energy:hour-price hour) 0)))
    (chart-card state "price" "Price, cents a kWh" 50
                (list (plain-series "Car charges" (held state #'price-when-charging) (picture:color :car) :area)
                      (plain-series "Price" (held state #'energy:hour-price) "#8A8F98"))
                width height "The price of each hour; the hours in which the car charges are filled")))

(defun battery-chart (state width height)
  (let ((now (energy:state-step state)) (all (levels state)))
    (chart-card state "level" "Battery, kWh" energy:+battery-capacity+
                (list (plain-series "Until now" (subseq all 0 (1+ now)) (picture:color :battery) :area)
                      (plain-series "Forecast" (nthcdr now all) (picture:color :battery)))
                width height "The level of the battery until now and as it is forecast")))

;;; The controls

(defun day-controls (state)
  (let ((step (energy:state-step state)) (playing (energy:state-playing state)))
    (ui:toolbar (list (ui:button "Back" :on-click (list :goto (1- step)) :enabled (plusp step) :key "back")
                      (if playing
                          (ui:button "Pause" :on-click '(:pause) :key "play")
                          (ui:button "Play" :on-click '(:play) :enabled (< step 23) :key "play"))
                      (ui:button "Next hour" :on-click (list :goto (1+ step)) :enabled (< step 23) :key "next")
                      (ui:button "Start again" :on-click '(:restart) :key "restart"))
                :label "The day" :key "day")))

(defun deadline-options ()
  (loop for step from (1+ energy:+car-arrives+) below energy:+hours+
        collect (cons (princ-to-string step) (energy:clock step))))

(defun suggestion-card (state)
  (let* ((suggestion (energy:state-suggestion state)) (id (energy:suggestion-id suggestion)))
    (ui:card (list (ui:text (energy:suggestion-words suggestion state) :key "words")
                   (ui:stack (list (ui:button "No, keep my plan" :on-click (list :answer id nil) :key "refuse")
                                   (ui:button "Use it" :on-click (list :answer id t) :key "approve"))
                             :direction :horizontal :key "answers"))
             :title "A suggestion" :key "suggestion")))

(defun planner (state)
  (let* ((plan (energy:state-plan state))
         (cost (energy:day-cost (energy:plan-day plan)))
         (at-once (energy:day-cost (energy:plan-at-once plan))))
    (ui:card (list* (ui:select-input "deadline" (deadline-options)
                                     :label "Car full by" :value (princ-to-string (energy:state-deadline state))
                                     :on-change '(:deadline) :key "deadline")
                    (ui:switch "grid-battery" :label "The battery may also buy cheap power"
                      :checked (energy:state-grid-battery state)
                      :on-change '(:grid-battery) :key "grid-battery")
                    (ui:heading (format nil "~a saved today" (energy:money (- at-once cost))) :level 2 :key "saved")
                    (ui:text (format nil "The day costs ~a with this plan, ~a when the car charges at once."
                                     (energy:money cost) (energy:money at-once))
                             :key "cost")
                    (ui:text (energy:plan-words plan) :key "why")
                    (if (energy:state-suggestion state)
                        (list (suggestion-card state))
                        (append (list (ui:button "Ask the assistant" :on-click '(:ask) :key "ask"
                                                                     :enabled (not (energy:state-grid-battery state))))
                                (and (energy:state-note state)
                                     (list (ui:text (energy:state-note state) :key "note"))))))
             :title "Plan for the car" :key "planner")))

(defun day-head (state)
  (ui:stack (list (ui:text "One made-up day. No real home, meter or tariff." :key "made-up")
                  (ui:heading (time-words state) :level 2 :key "time")
                  (day-controls state))
            :gap :s :key "head"))
