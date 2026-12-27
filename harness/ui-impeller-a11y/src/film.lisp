(in-package #:harness-demos-ui-impeller-a11y)

;;; The video: the script's stills, each a frame that the backend read back from the hidden
;;; window, with a panel beside it that says what the client reads and does. The panel is a second
;;; program, drawn after the desk has closed, so that the client never had it in its window.

(defconstant +panel-width+ 560)
(defconstant +stills-per-second+ 4 "The film is made of stills; ffmpeg repeats them.")
(defconstant +frames-per-second+ 30)
(defconstant +film-width+ 1980)
(defconstant +film-height+ 960)

(defclass panel ()
  ()
  (:documentation "The model is a beat of the script, with its :NUMBER and the :COUNT of all."))

(defmethod ui:ui-init ((program panel)) '())
(defmethod ui:ui-update ((program panel) model message)
  (declare (ignore model))
  message)

(defun panel-card (title key lines)
  (ui:card (loop for line in lines
                 for i from 0
                 collect (ui:text line :key (format nil "line-~d" i)))
           :title title :key key))

(defmethod ui:ui-view ((program panel) model)
  (destructuring-bind (&key title at does then (then-title "What came of it") number count
                       &allow-other-keys)
      model
    (ui:window
     (list (ui:badge (format nil "The client's side~@[, step ~d of ~d~]" number count)
                     :status :info :key "whose")
           (ui:text "A second process, through UI Automation. This panel is drawn by the demo." :key "about")
           (ui:heading (or title "") :level 1 :key "title")
           (and at
                (ui:card
                 (list (ui:kv-list
                        (list (cons "Kind" (getf at :kind))
                              (cons "Name" (getf at :name))
                              (cons "Value" (let ((value (getf at :value)))
                                              (cond ((null value) "none")
                                                    ((equal value "") "empty")
                                                    (t (format nil "~a" value)))))
                              (cons "State" (format nil "~:[none~;~:*~{~a~^, ~}~]" (getf at :states))))
                        :key "element"))
                 :title "It reads" :key "reads"))
           (and does (panel-card "It does" "does" (list does)))
           (and then (panel-card then-title "then" then)))
     :key "main" :title "The client's side")))

(defun outline (octets width height place thickness color)
  "Draw a frame around PLACE, (X Y WIDTH HEIGHT), into the RGBA picture OCTETS, inside its edges."
  (destructuring-bind (x y w h) (mapcar #'round place)
    (let ((left (max 0 (- x thickness))) (right (min width (+ x w thickness)))
          (top (max 0 (- y thickness))) (bottom (min height (+ y h thickness))))
      (flet ((fill-box (x0 y0 x1 y1)
               (loop for row from (max 0 y0) below (min height y1)
                     do (loop for column from (max 0 x0) below (min width x1)
                              do (replace octets color :start1 (* 4 (+ column (* row width))))))))
        (fill-box left top right (+ top thickness))
        (fill-box left (- bottom thickness) right bottom)
        (fill-box left top (+ left thickness) bottom)
        (fill-box (- right thickness) top right bottom)))))

(defun side-by-side (left right)
  "The octets of two pictures of one height as one, and its width and height."
  (let* ((height (image:image-height left))
         (one (* 4 (image:image-width left)))
         (other (* 4 (image:image-width right)))
         (octets (make-array (* height (+ one other)) :element-type '(unsigned-byte 8))))
    (unless (= height (image:image-height right)) (error "The two pictures differ in height."))
    (dotimes (row height)
      (let ((start (* row (+ one other))))
        (replace octets (image:image-pixels left) :start1 start :start2 (* row one) :end2 (* (1+ row) one))
        (replace octets (image:image-pixels right) :start1 (+ start one)
                                                   :start2 (* row other) :end2 (* (1+ row) other))))
    (values octets (floor (+ one other) 4) height)))

(defun ffmpeg-command (path width height)
  "Raw pictures of WIDTH by HEIGHT on its input, the film at PATH."
  (list "ffmpeg" "-y" "-loglevel" "error"
        "-f" "rawvideo" "-pixel_format" "rgba"
        "-video_size" (format nil "~dx~d" width height)
        "-framerate" (princ-to-string +stills-per-second+) "-i" "-"
        "-vf" (format nil "scale=~d:~d:flags=area" +film-width+ +film-height+)
        "-r" (princ-to-string +frames-per-second+)
        "-c:v" "libx264" "-pix_fmt" "yuv420p" "-crf" "21" "-preset" "slow"
        "-movflags" "+faststart"
        path))

(defun write-film (path beats)
  "Draw the panels of BEATS and pipe each still with its panel to ffmpeg -> the seconds."
  (let ((ffmpeg nil) (stills 0))
    (unwind-protect
         (call-with-stage
          (lambda (stage)
            (loop for beat in beats
                  for number from 1
                  do (ui:ui-send (list* :number number :count (length beats) beat) (stage-run stage))
                     (settle stage)
                     (let* ((desk (getf beat :picture))
                            (thickness (* 3 (round (image:image-width desk) +desk-width+)))
                            (pixels (copy-seq (image:image-pixels desk))))
                       (when (getf beat :place)
                         (outline pixels (image:image-width desk) (image:image-height desk)
                                  (getf beat :place) thickness #(232 89 12 255)))
                       (multiple-value-bind (octets width height)
                           (side-by-side (image:make-image :width (image:image-width desk)
                                                           :height (image:image-height desk)
                                                           :pixels pixels)
                                         (stage-picture stage))
                         (unless ffmpeg
                           (setf ffmpeg (process:launch (ffmpeg-command path width height)
                                                        :input :stream :output :inherit
                                                        :error-output :inherit :element-type :octets)))
                         (dotimes (i (* +stills-per-second+ (getf beat :seconds)))
                           (write-sequence octets (process:stdin ffmpeg))
                           (incf stills))))))
          :program (make-instance 'panel) :width +panel-width+ :scheme :dark)
      (when ffmpeg
        (close (process:stdin ffmpeg))
        (process:wait ffmpeg)))
    (check (eql 0 (process:exit-code ffmpeg)) "ffmpeg ended with ~a" (process:exit-code ffmpeg))
    (/ stills +stills-per-second+)))

(defun play-film (path)
  "The script with pictures and the film at PATH, in the Lisp on the private desktop -> its report."
  (setf *film-p* t)
  (with-report ()
    (let* ((beats (visit)) (seconds (write-film path beats)))
      (check (<= 10 seconds 40) "the film is ~a seconds long" seconds)
      (out "~%~a: ~d steps, ~,1f seconds, ~d by ~d" (file-namestring path) (length beats) seconds
           +film-width+ +film-height+))))

(defun record (&key (path (asdf:system-relative-pathname "harness-demos-ui-impeller-a11y"
                                                         "ui-impeller-a11y.mp4")))
  "Make the video at PATH with the ffmpeg on the path: the same script as MAIN's, with the same
checks. Signals an error when one fails."
  (let ((report (on-private-desktop (format nil "(play-film ~s)" (uiop:native-namestring path)))))
    (say-watcher)
    (out "~%~d checks, ~d failed" (getf report :checks) (length (getf report :failed)))
    (stop-on-failure (getf report :failed))))
