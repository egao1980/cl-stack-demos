;;;; ui-backend-webview 0.10.0: a drawing in the page that follows a slider, seen in a
;;;; headless Chrome or Edge. Until 0.10.0 a drawing-view was an empty box.

(in-package #:harness-demos-ui-webview/page)

;;; The program --------------------------------------------------------------

(defclass sunny-room () ()
  (:documentation "A room and where the sun falls at an hour of the day. The model is a plist: :HOUR,
:TURN the angle of the desk, :NAME what is written on it, :WIDTH of the drawing or NIL."))

(defmethod ui:ui-init ((app sunny-room))
  (list :caption "" :hour 9 :turn 0 :name "Desk" :width nil))

(defmethod ui:ui-update ((app sunny-room) model message)
  (destructuring-bind (what value) message
    (if (eq what :caption)
        (list* :caption value model)
        (list* :last message what value model))))

(defun rgb (red green blue &optional (alpha 1))
  (list :rgba red green blue alpha))

(defun written (string x y &rest style)
  (canvas:draw-text string x y (apply #'canvas:make-text-style style)))

(defun room-picture (model)
  "The draw list: a unit is a pixel, the room is 640 by 360 at (20, 20)."
  (destructuring-bind (&key hour turn name &allow-other-keys) model
    (let* ((day (/ (- hour 6) 12))             ; 0 at six in the morning, 1 at six in the evening
           (lean (* 420 (- day 1/2)))          ; how far the light has moved at the far wall
           (warm (round (* 170 (abs (- day 1/2)))))
           (night (rgb 20 30 60 (* 1.2 (expt (- day 1/2) 2)))))
      (canvas:make-draw-list
       (canvas:draw-shadow '(:rounded-rect 20 20 640 360 (12 12 12 12)) (rgb 0 0 0 0.45) :blur 8 :dy 6)
       (canvas:draw-save)
       (canvas:draw-clip-rounded-rect 20 20 640 360 12)
       (canvas:draw-rect 20 20 640 360 (canvas:make-linear-gradient 20 20 20 380 (list (list 0 (rgb 214 178 134))
                                                                                        (list 1 (rgb 168 124 82)))))
       (loop for y from 50 to 350 by 30
             collect (canvas:draw-line 20 y 660 y (rgb 90 60 30 0.25)))
       ;; the light from the window, with a soft edge
       (canvas:draw-path (list (canvas:path-move 240 20) (canvas:path-line 440 20)
                               (canvas:path-line (+ 500 lean) 380) (canvas:path-line (+ 180 lean) 380)
                               (canvas:path-close))
                         (canvas:make-fill-paint (rgb 255 (- 246 warm) (- 200 warm) 0.6) :blur 4))
       ;; the desk
       (canvas:draw-save)
       (canvas:draw-translate 340 230)
       (canvas:draw-rotate turn)
       (canvas:draw-shadow '(:rounded-rect -90 -45 180 90 (8 8 8 8)) (rgb 0 0 0 0.5) :blur 6 :dx (/ lean 30) :dy 8)
       (canvas:draw-rounded-rect -90 -45 180 90 8 (rgb 96 56 28))
       (canvas:draw-rounded-rect -90 -45 180 90 8 (canvas:make-stroke-paint (rgb 60 32 14) :width 3))
       (written name -84 -12 :size 18 :color (rgb 255 240 220) :max-lines 1)
       (canvas:draw-restore)
       (canvas:draw-rect 20 20 640 360 night)
       (canvas:draw-restore)
       ;; the window, and how wide it is
       (canvas:draw-line 240 20 440 20 (canvas:make-stroke-paint (rgb 120 200 255) :width 8))
       (canvas:draw-line 240 40 440 40 (canvas:make-stroke-paint (rgb 40 30 20) :dashes '(6 4)))
       (canvas:draw-text "2.4 m" 240 44 (canvas:make-text-style :size 13 :align :center) :width 200)
       ;; the clock
       (canvas:draw-save)
       (canvas:draw-translate 600 80)
       (canvas:draw-oval -34 -34 68 68 (canvas:make-radial-gradient 0 0 34 (list (list 0 (rgb 255 255 255)) (list 1 (rgb 215 220 230)))))
       (canvas:draw-oval -34 -34 68 68 (canvas:make-stroke-paint (rgb 40 40 50) :width 3))
       (loop for hour below 12
             collect (list (canvas:draw-save) (canvas:draw-rotate (* 30 hour))
                           (canvas:draw-line 0 -30 0 -25 (rgb 40 40 50)) (canvas:draw-restore)))
       (canvas:draw-save)
       (canvas:draw-rotate (* 30 (mod hour 12)))
       (canvas:draw-line 0 4 0 -17 (canvas:make-stroke-paint (rgb 40 40 50) :width 4 :cap :round))
       (canvas:draw-restore)
       (canvas:draw-rotate (* 360 (mod hour 1)))
       (canvas:draw-line 0 4 0 -26 (canvas:make-stroke-paint (rgb 200 40 40) :width 2 :cap :round))
       (canvas:draw-restore)))))

(defmethod ui:ui-view ((app sunny-room) model)
  (ui:window
   (list (ui:heading (getf model :caption) :level 3 :key "caption")
         (ui:slider "hour" :label "Hour" :min 6 :max 18 :step 1/4 :value (getf model :hour) :on-change :hour :key "hour")
         (ui:slider "turn" :label "Desk" :min 0 :max 90 :step 5 :value (getf model :turn) :on-change :turn :key "turn")
         (ui:drawing-view :draw-list (if (getf model :broken) '((:rotate :a-little)) (room-picture model)) :width (getf model :width) :height 400 :key "room"
                          :a11y '(:label "The room" :description "The desk and where the sun falls")))
   :title "A sunny room" :key "main"))

;;; The person ----------------------------------------------------------------

(defun in-drawing (control)
  (js "(() => { const d = document.querySelector('~A'); return ~A; })()" (node "room") control))

(defparameter *arrow-right* '("ArrowRight" 39))
(defparameter *arrow-left* '("ArrowLeft" 37))

(defun slide (name key times)
  (js "document.querySelector('~A input').focus()" (node name))
  (loop repeat times do (apply #'press key)))

(defun drawings-steps ()
  (step-by-step
    ("A room at nine: a draw list of canvas-protocol, as SVG in the page"
     (and (< 30 (in-drawing "d.querySelectorAll('svg *').length")) (search "Desk" (in-drawing "d.textContent")))
     (picture 1.5))
    ("The hour goes on, a quarter at each key: the light moves, and the clock"
     (= 14 (model :hour))
     (slide "hour" *arrow-right* 20))
    ("The desk is turned, its shadow and its name with it"
     (= 45 (model :turn))
     (slide "turn" *arrow-right* 9))
    ("The slider has kept the focus: only the drawing was sent"
     (js "document.activeElement === document.querySelector('~A input')" (node "turn"))
     (slide "turn" *arrow-left* 5))
    ("An agent names the desk: the name is a text in the picture, not markup"
     (and (search "onclick" (in-drawing "d.textContent")) (eql 0 (in-drawing "d.querySelectorAll('b, [onclick]').length")))
     (ui:ui-send '(:name "<b onclick=alert(1)>") *run*)
     (picture 1.5))
    ("In less room the drawing is cut, not made smaller"
     (eql 420 (in-drawing "d.querySelector('svg').getBoundingClientRect().width"))
     (ui:ui-send '(:name "Desk") *run*)
     (ui:ui-send '(:width 420) *run*)
     (picture 1.5))
    ("The system turns dark: the page follows, the drawing has its own colours"
     (js "matchMedia('(prefers-color-scheme: dark)').matches")
     (ui:ui-send '(:width nil) *run*)
     (colours "dark")
     (picture 1))
    ("Towards the evening"
     (= 18 (model :hour))
     (slide "hour" *arrow-right* 16)
     (picture 1.5))))

;;; What cannot be drawn -------------------------------------------------------

(defun use-sunny-room (report backend-for-drawings handler function)
  "Run the program with BACKEND-FOR-DRAWINGS and call FUNCTION with the run when a page could show it.
HANDLER gets the errors of the run. REPORT is what is tried."
  (format t "~&~%~A:~%" report)
  (let* ((backend (webview:make-webview-backend :mode :browser :open nil))
         (thread (bt:make-thread
                  (lambda ()
                    (let ((canvas:*drawing-backend* backend-for-drawings))
                      (handler-bind ((ui:ui-error handler))
                        (ui:run-ui (make-instance 'sunny-room) :backend backend :name "refused"))))
                  :name "refused")))
    (unwind-protect
         (and (wait-until (lambda () (and (ui:find-ui-run "refused") (plusp (webview:webview-backend-commit backend)))))
              (funcall function (ui:find-ui-run "refused")))
      (let ((run (ui:find-ui-run "refused")))
        (when run (ui:ui-stop run)))
      (bt:join-thread thread))))

(defun refused-drawings ()
  "-> true when nobody to draw, and a list that cannot be drawn, were both said and got over."
  (let ((nobody nil) (cause nil))
    (and (use-sunny-room "The same program where no library draws" nil
                         (lambda (condition)
                           (when (typep condition 'ui:ui-unsupported-node)
                             (setf nobody t)
                             (ui:use-placeholder condition)))
                         (lambda (run)
                           (declare (ignore run))
                           (format t "    ui-unsupported-node~%    restart use-placeholder: a text in the drawing's place~%")
                           nobody))
         (use-sunny-room "A list with an operation that is none, (:rotate :a-little)" canvas:*drawing-backend*
                         (lambda (condition)
                           (when (typep condition 'ui:ui-backend-error)
                             (setf cause (ui:ui-error-cause condition))
                             (continue condition)))
                         (lambda (run)
                           (ui:ui-send '(:name "Table") run)
                           (ui:ui-send '(:broken t) run)
                           (let ((told (wait-until (lambda () cause))))
                             (format t "    ui-backend-error, cause ~(~A~)~%    restart continue: the picture before it stays~%"
                                     (and told (type-of cause)))
                             told))))))

(defun run-drawings (&key frames)
  "Show the drawing. -> true when every step did what it says."
  (let ((shown (use-program (make-instance 'sunny-room) #'drawings-steps :frames frames :width 760 :height 640)))
    (and (refused-drawings) shown)))
