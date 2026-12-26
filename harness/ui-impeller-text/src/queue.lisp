(in-package #:harness-demos-ui-impeller-text)

;;; Input, put into the queue of the session's own SDL as SDL's events: the way a real key takes
;;; from there on. Nothing goes to the system's keyboard, and no other window can get any of it.

(defun queue-event (stage type struct &rest slots)
  "Queue an SDL event of TYPE with SLOTS of the foreign STRUCT for the window of STAGE, and let
the run take it."
  (let ((union '(:union sdl:sdl-event)))
    (cffi:with-foreign-object (event union)
      (dotimes (i (cffi:foreign-type-size union))
        (setf (cffi:mem-aref event :uint8 i) 0))
      (setf (cffi:foreign-slot-value event union :type) type
            (cffi:foreign-slot-value event struct :window-id)
            (sdl:sdl-get-window-id (backend:impeller-window (stage-backend stage))))
      (loop for (slot value) on slots by #'cddr
            do (setf (cffi:foreign-slot-value event struct slot) value))
      (sdl3:with-sdl3-float-traps (sdl:sdl-push-event event)))
    (settle stage)))

;;; Keys ------------------------------------------------------------------------------

(defparameter *keys*
  `(("ArrowLeft" . ,sdl:+sdlk-left+) ("ArrowRight" . ,sdl:+sdlk-right+)
    ("ArrowUp" . ,sdl:+sdlk-up+) ("ArrowDown" . ,sdl:+sdlk-down+)
    ("Home" . ,sdl:+sdlk-home+) ("End" . ,sdl:+sdlk-end+)
    ("Enter" . ,sdl:+sdlk-return+) ("Tab" . ,sdl:+sdlk-tab+) ("Escape" . ,sdl:+sdlk-escape+)
    ("Space" . ,sdl:+sdlk-space+)
    ("Backspace" . ,sdl:+sdlk-backspace+) ("Delete" . ,sdl:+sdlk-delete+))
  "SDL's keycodes by the names the chords use; any other key is its own character.")

(defparameter *modifiers*
  `(("Ctrl" . ,sdl:+sdl-kmod-lctrl+) ("Shift" . ,sdl:+sdl-kmod-lshift+)))

(defun key (stage chord &optional (seconds 0.12))
  "The keys of CHORD, as \"Ctrl+Shift+ArrowLeft\", go down once."
  (let* ((parts (uiop:split-string chord :separator "+"))
         (name (car (last parts))))
    (queue-event stage sdl:+sdl-event-key-down+ '(:struct sdl:sdl-keyboard-event)
                 :key (or (cdr (assoc name *keys* :test #'string=)) (char-code (char name 0)))
                 :mod (loop for modifier in (butlast parts)
                            sum (cdr (assoc modifier *modifiers* :test #'string=)))
                 :down t)
    (pause stage seconds)))

(defun keys (stage chord times &optional (seconds 0.12))
  (dotimes (i times) (key stage chord seconds)))

;;; Text ------------------------------------------------------------------------------

(defun text-event (stage text)
  "SDL's event of an entered TEXT. An input method and AltGr give only this one."
  (cffi:with-foreign-string (pointer text :encoding :utf-8)
    (queue-event stage sdl:+sdl-event-text-input+ '(:struct sdl:sdl-text-input-event)
                 :text pointer)))

(defun type-text (stage text &optional (seconds 0.066))
  "TEXT letter by letter, each as a keyboard gives it: the key, then its text."
  (loop for character across text
        do (when (< 31 (char-code character) 127)
             (queue-event stage sdl:+sdl-event-key-down+ '(:struct sdl:sdl-keyboard-event)
                          :key (char-code (char-downcase character))
                          :mod (if (upper-case-p character) sdl:+sdl-kmod-lshift+ 0)
                          :down t))
           (text-event stage (string character))
           (pause stage seconds)))

(defun composition-event (stage text &optional (start -1) (length -1))
  "SDL's event of a composition: the caret at START, a clause of LENGTH from there. -1 is SDL's
word for unknown."
  (cffi:with-foreign-string (pointer text :encoding :utf-8)
    (queue-event stage sdl:+sdl-event-text-editing+ '(:struct sdl:sdl-text-editing-event)
                 :text pointer :start start :length length)))

;;; Pointer ---------------------------------------------------------------------------

(defun pointer-pixels (stage)
  "The pointer in SDL's coordinates, two values."
  (let ((factor (/ (core:rendered-backend-scale (stage-backend stage))
                   (sdl3:window-pixel-density (backend:impeller-window (stage-backend stage))))))
    (destructuring-bind (x y) (stage-pointer stage)
      (values (float (* x factor) 1f0) (float (* y factor) 1f0)))))

(defun move-pointer (stage x y)
  (setf (stage-pointer stage) (list x y))
  (multiple-value-bind (px py) (pointer-pixels stage)
    (queue-event stage sdl:+sdl-event-mouse-motion+ '(:struct sdl:sdl-mouse-motion-event)
                 :x px :y py))
  (shoot stage))

(defun glide (stage target &optional (seconds 0.4))
  "Move the pointer to TARGET, (X Y), slower at both ends."
  (destructuring-bind (from-x from-y) (or (stage-pointer stage) (list (/ +width+ 2) +height+))
    (destructuring-bind (to-x to-y) target
      (loop with steps = (max 1 (round (* seconds +frames-per-second+)))
            for i from 1 to steps
            for part = (/ (- 1 (cos (* pi (/ i steps)))) 2)
            do (move-pointer stage
                             (if (= i steps) to-x (+ from-x (* part (- to-x from-x))))
                             (if (= i steps) to-y (+ from-y (* part (- to-y from-y)))))))))

(defun button-event (stage type down-p clicks)
  (setf (stage-pressed-p stage) down-p)
  (multiple-value-bind (px py) (pointer-pixels stage)
    (queue-event stage type '(:struct sdl:sdl-mouse-button-event)
                 :button 1 :down down-p :clicks clicks :x px :y py))
  (shoot stage 2))

(defun click (stage target &key (clicks 1) (seconds 0.4))
  "CLICKS presses of the left button at TARGET, (X Y)."
  (glide stage target seconds)
  (loop for click from 1 to clicks
        do (button-event stage sdl:+sdl-event-mouse-button-down+ t click)
           (button-event stage sdl:+sdl-event-mouse-button-up+ nil click)))

;;; What the script reads -------------------------------------------------------------

(defun prop (stage key-path name)
  "The prop NAME of a mounted node, as anybody may read it on any backend."
  (getf (ui:ui-node-props key-path :run (stage-run stage)) name))

(defun field-point (stage key-path across)
  "(X Y), a point ACROSS of the way, 0 to 1, along the control of the field at KEY-PATH."
  (destructuring-bind (x y width height) (core:rendered-visible-rectangle (stage-run stage) key-path)
    (list (+ x (* width across)) (+ y (* height 7/10)))))
