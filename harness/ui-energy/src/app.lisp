(in-package #:harness-demos-ui-energy)

;;;; The program. Its model is the last state the home told it; all that a person or an agent does is
;;;; told to the home, which tells every run.

(defclass app ()
  ((home :initarg :home :reader app-home)
   (clock :initarg :clock :initform (lambda () (/ (get-internal-real-time) internal-time-units-per-second))
          :reader app-clock :documentation "Seconds. All views of one home share it."))
  (:documentation "One view of a home."))

(defparameter *view-rules*
  '((logic-protocol:rule (:phone ?v) :- (:view-fact ?v :width ?w) (< ?w 600))
    (logic-protocol:rule (:tablet ?v) :- (:view-fact ?v :width ?w) (>= ?w 600) (< ?w 1000)))
  "Which layout a view gets. One that does not say how wide it is gets the wide one.")

(defmethod ui:ui-init ((program app))
  (energy:home-state (app-home program)))

(defun tell-home (program message)
  (ui:effect (lambda () (energy:tell (app-home program) message) nil)))

(defun wish (program key value)
  "Tell the home that KEY is wanted to be VALUE. What a person sets is set; what an agent sets is asked."
  (tell-home program (if (eq ui:*ui-event-origin* :agent)
                         (list :suggest ui:*ui-agent* key value)
                         (list key value))))

(defmethod ui:ui-update ((program app) state message)
  (destructuring-bind (kind &rest arguments) message
    (ecase kind
      (:home (let ((new (first arguments)))
               (if (> (energy:state-version new) (energy:state-version state)) new state)))
      (:deadline (values state (wish program :deadline (parse-integer (first arguments)))))
      (:grid-battery (values state (wish program :grid-battery (first arguments))))
      (:tick (values state (tell-home program (list :tick (funcall (app-clock program))))))
      (:ask (let ((run ui:*ui*))
              (values state (ui:task (lambda () (ask-the-assistant run) nil)))))
      ((:play :pause :goto :restart :answer) (values state (tell-home program message))))))

(defmethod ui:ui-subscriptions ((program app) state)
  (when (energy:state-playing state)
    (list (ui:every 1/4 '(:tick)))))

(defun wide-page (state)
  "The page scrolls by itself, so there is no scroll box in it. All of it fits a height of 1000."
  (ui:stack (list (day-head state)
                  (ui:grid (list (flow-view state 500 360) (planner state)) :columns 2 :key "top")
                  (flow-cards state 5)
                  (ui:grid (list (power-chart state 330 190) (price-chart state 330 190) (battery-chart state 330 190))
                           :columns 3 :key "charts"))
            :key "page"))

(defun small-page (state columns width picture-height)
  (ui:scroll (list (ui:stack (list (day-head state) (flow-view state width picture-height)
                                   (planner state) (flow-cards state columns)
                                   (power-chart state width 240) (price-chart state width 240)
                                   (battery-chart state width 240))
                             :key "parts"))
             :label "Home energy" :key "page"))

(defmethod ui:ui-view ((program app) state)
  (ui:window (list (ui:choose (list (ui:alternative (small-page state 2 320 330) :when '(:phone ?view) :name :phone)
                                    (ui:alternative (small-page state 5 740 400) :when '(:tablet ?view) :name :tablet)
                                    (ui:alternative (wide-page state) :name :wide))
                              :key "layout"))
             :title "Home energy" :key "main"))
