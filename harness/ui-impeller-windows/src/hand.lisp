(in-package #:harness-demos-ui-impeller-windows)

;;; What a person does, put into the queue of the session's own SDL as SDL's events for one of its
;;; windows. Nothing goes to the system: no other window hears of it. Places are on the film, so
;;; that the pointer can go from one window to the other.

(defun queue-event (stage window type struct &rest slots)
  "Queue an SDL event of TYPE with SLOTS of the foreign STRUCT for the window with the key WINDOW."
  (let ((union '(:union sdl:sdl-event)))
    (cffi:with-foreign-object (event union)
      (dotimes (i (cffi:foreign-type-size union))
        (setf (cffi:mem-aref event :uint8 i) 0))
      (setf (cffi:foreign-slot-value event union :type) type
            (cffi:foreign-slot-value event struct :window-id)
            (sdl:sdl-get-window-id (backend:impeller-window (stage-backend stage) (list window))))
      (loop for (slot value) on slots by #'cddr
            do (setf (cffi:foreign-slot-value event struct slot) value))
      (sdl3:with-sdl3-float-traps (sdl:sdl-push-event event)))))

(defun window-under (stage)
  "The key of the window under the pointer, or NIL between the windows."
  (destructuring-bind (x y) (stage-pointer stage)
    (loop for (key left top) in *places*
          when (and (<= 0 (- x left)) (< (- x left) (window-width stage key))
                    (<= 0 (- y top)) (< (- y top) +height+))
            return key)))

(defun place-in (stage window)
  "The pointer in SDL's coordinates of WINDOW, as the slots of an event."
  (let ((factor (/ (core:rendered-backend-scale (stage-backend stage))
                   (sdl3:window-pixel-density
                    (backend:impeller-window (stage-backend stage) (list window))))))
    (destructuring-bind (left top) (rest (assoc window *places* :test #'equal))
      (destructuring-bind (x y) (stage-pointer stage)
        (list :x (float (* (- x left) factor) 1f0) :y (float (* (- y top) factor) 1f0))))))

;;; ---- the pointer ----

(defun move-pointer (stage x y)
  "With the button down the window it was pressed in goes on hearing of the pointer."
  (setf (stage-pointer stage) (list x y))
  (let ((window (if (stage-pressed-p stage) (stage-hovered stage) (window-under stage))))
    (when (and (stage-hovered stage) (not (equal window (stage-hovered stage))))
      (queue-event stage (stage-hovered stage) sdl:+sdl-event-window-mouse-leave+
                   '(:struct sdl:sdl-window-event)))
    (setf (stage-hovered stage) window)
    ;; while something from the desktop is dragged a window hears of the drag and not of the pointer
    (when (and window (not (stage-carried-p stage)))
      (apply #'queue-event stage window sdl:+sdl-event-mouse-motion+
             '(:struct sdl:sdl-mouse-motion-event) (place-in stage window))))
  (shoot stage))

(defun glide (stage target &optional (seconds 0.5))
  "Move the pointer to TARGET, (X Y), slower at both ends."
  (destructuring-bind ((from-x from-y) (to-x to-y)) (list (stage-pointer stage) target)
    (loop with steps = (max 1 (round (* seconds +frames-per-second+)))
          for i from 1 to steps
          for part = (rational (/ (- 1 (cos (* pi (/ i steps)))) 2))
          do (move-pointer stage
                           (if (= i steps) to-x (+ from-x (* part (- to-x from-x))))
                           (if (= i steps) to-y (+ from-y (* part (- to-y from-y))))))))

(defun button (stage down-p)
  (setf (stage-pressed-p stage) down-p)
  (let ((window (or (stage-hovered stage) (error "The pointer is over no window."))))
    (apply #'queue-event stage window
           (if down-p sdl:+sdl-event-mouse-button-down+ sdl:+sdl-event-mouse-button-up+)
           '(:struct sdl:sdl-mouse-button-event) :button 1 :down down-p :clicks 1
           (place-in stage window)))
  (shoot stage 3))

(defun click (stage target &optional (seconds 0.5))
  (glide stage target seconds)
  (button stage t)
  (button stage nil))

(defun drag (stage from to &optional (seconds 0.9))
  (glide stage from)
  (button stage t)
  (glide stage to seconds)
  (button stage nil))

;;; ---- from the desktop ----

(defun drop (stage window type strings)
  "What SDL queues when STRINGS, paths or texts by TYPE, are let go over WINDOW."
  (let ((place (place-in stage window)) (struct '(:struct sdl:sdl-drop-event))
        (foreign (mapcar (lambda (string) (cffi:foreign-string-alloc string :encoding :utf-8)) strings)))
    (unwind-protect
         (flet ((queue (type &rest slots)
                  (apply #'queue-event stage window type struct (append slots place))))
           (queue sdl:+sdl-event-drop-begin+)
           (queue sdl:+sdl-event-drop-position+)
           (dolist (string foreign) (queue type :data string))
           (queue sdl:+sdl-event-drop-complete+)
           (settle stage))
      (mapc #'cffi:foreign-string-free foreign))))

(defun bring (stage target type strings)
  "Something from the desktop is carried to TARGET, (X Y) on the film, and dropped there."
  (setf (stage-carried-p stage) t)
  (glide stage target 0.9)
  (setf (stage-carried-p stage) nil)
  (drop stage (window-under stage) type strings)
  (shoot stage 3))

;;; ---- the border and the tray ----

(defun resize (stage window width)
  "The person drags the border of WINDOW until it is WIDTH units wide."
  (let* ((native (backend:impeller-window (stage-backend stage) (list window)))
         (factor (/ (core:rendered-backend-scale (stage-backend stage))
                    (sdl3:window-pixel-density native))))
    (sdl3:with-sdl3-float-traps
      (sdl:sdl-set-window-size native (round (* width factor)) (round (* +height+ factor)))
      ;; where the system gives the size later this waits for it
      (sdl:sdl-sync-window native)))
  (shoot stage))

(defun choose-in-tray (stage path)
  "A choice in the tray's menu, as a host tells it: this window system shows no icon to click."
  (setf (stage-chosen stage) path)
  (core:rendered-input (stage-run stage) (list :tray :key-path path))
  (settle stage))

;;; ---- places ----

(defun on-film (stage key-path &key (across 1/2) (down 1/2) (part :self) index)
  "(X Y) on the film: a point of the node at KEY-PATH, ACROSS and DOWN of its size."
  (let ((window (first key-path)))
    (destructuring-bind (left top) (rest (assoc window *places* :test #'equal))
      (destructuring-bind (x y width height)
          (or (core:with-rendered-window ((stage-run stage) (list window))
                (core:rendered-rectangle (stage-run stage) key-path part index))
              (error "~s does not show." key-path))
        (list (+ left x (* across width)) (+ top y (* down height)))))))
