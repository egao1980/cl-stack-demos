(in-package #:harness-demos-ui-impeller-windows)

;;; The video. The script goes three times: once to learn what stands beside the windows, the
;;; panels, which a program of their own then draws, and once more with every frame on the film.

;;; ---- the panels ----

(defclass panels () ()
  (:documentation "The model is a PANEL-STATE. One drawing: the windows' titles in the strip above,
and below them the caption and the tray."))

(defmethod ui:ui-init ((program panels)) nil)
(defmethod ui:ui-update ((program panels) model message) (declare (ignore model)) message)

(defun tray-drawing (tray chosen)
  (let ((x 816) (y 80))
    (append
     (list (canvas:draw-rounded-rect (- x 12) 38 380 134 8 (fill-of #x303a48))
           (words "The tray as data. No icon is shown." x 42 12 #x9fb0c3)
           (words (getf tray :tooltip) x 58 15 #xffffff :weight 700))
     (loop for entry in (getf tray :entries)
           for separator-p = (eq (getf entry :kind) :separator)
           for colour = (if (getf entry :enabled) #xffffff #x7d8a9a)
           append (append
                   (when (equal (getf entry :key-path) chosen)
                     (list (canvas:draw-rounded-rect (- x 6) (- y 1) 368 22 4 (fill-of #xe8590c))))
                   (when (eq (getf entry :kind) :checkbox)
                     (cons (canvas:draw-rounded-rect x (+ y 4) 13 13 2 (pen colour 3/2))
                           (when (getf entry :checked)
                             (list (canvas:draw-path (list (canvas:path-move (+ x 3) (+ y 11))
                                                           (canvas:path-line (+ x 6) (+ y 14))
                                                           (canvas:path-line (+ x 11) (+ y 7)))
                                                     (pen colour 2))))))
                   (list (if separator-p
                             (canvas:draw-line x (+ y 4) (+ x 356) (+ y 4) (pen #x55616f 1))
                             (words (getf entry :label) (+ x 22) y 14 colour))))
           do (incf y (if separator-p 9 24))))))

(defmethod ui:ui-view ((program panels) state)
  (flet ((title (text x width)
           (list (canvas:draw-rounded-rect x 6 width 40 8 (fill-of #x3a4656))
                 (words text (+ x 12) 10 14 #xffffff))))
    (ui:window
     (list (ui:drawing-view
            :key "panel" :width +film-width+ :height (+ +strip-height+ +panel-height+)
            :draw-list
            (append
             (list (canvas:draw-rect 0 0 +film-width+ (+ +strip-height+ +panel-height+) (fill-of #x232b36)))
             (when state
               (append
                (title "Walking club: routes" 12 (getf state :width))
                (title "Walking club: map" 664 +map-window-width+)
                ;; the strip ends here, and with it the lower corners of the titles
                (list (canvas:draw-rect 0 +strip-height+ +film-width+ +panel-height+ (fill-of #x232b36))
                      (words (first (getf state :caption)) 16 52 26 #xffffff :weight 700)
                      (canvas:draw-text (second (getf state :caption)) 16 94
                                        (canvas:make-text-style :size 18 :color (color #xd5dde6)
                                                                :families "sans-serif")
                                        :width 760))
                (loop for tray in (getf state :trays)
                      append (tray-drawing tray (getf state :chosen))))))))
     :key "panels" :title "Panels")))

(defun draw-panels (states)
  "(STATE . IMAGE) for each of STATES."
  (with-stage (stage (make-instance 'panels))
    (loop for state in states
          do (ui:ui-send state (stage-run stage))
             (settle stage)
          collect (cons state (ui:ui-capture '("panels" "panel") :run (stage-run stage))))))

;;; ---- ffmpeg ----

(defun ffmpeg-command (path width height)
  "Raw pictures of WIDTH by HEIGHT on its input, the film at PATH."
  (list "ffmpeg" "-y" "-loglevel" "error"
        "-f" "rawvideo" "-pixel_format" "rgba"
        "-video_size" (format nil "~dx~d" width height)
        "-framerate" (princ-to-string +frames-per-second+) "-i" "-"
        "-vf" (format nil "scale=~d:~d:flags=area" +film-width+ +film-height+)
        "-c:v" "libx264" "-pix_fmt" "yuv420p" "-crf" "21" "-preset" "slow"
        "-movflags" "+faststart"
        (uiop:native-namestring path)))

(defun call-with-film (path panels scale function)
  "Call FUNCTION while the pictures of the stage go to the film at PATH. -> the frames."
  (let ((ffmpeg (process:launch (ffmpeg-command path (round (* +film-width+ scale)) (round (* +film-height+ scale)))
                                :input :stream :output :inherit :error-output :inherit
                                :element-type :octets)))
    (setf *film* (make-instance 'film :stream (process:stdin ffmpeg) :panels panels))
    (unwind-protect
         (progn (funcall function) (film-frames *film*))
      (setf *film* nil)
      (close (process:stdin ffmpeg))
      (process:wait ffmpeg)
      (unless (eql 0 (process:exit-code ffmpeg))
        (error "ffmpeg ended with ~a." (process:exit-code ffmpeg))))))

(defun record (&key (path (asdf:system-relative-pathname "harness-demos-ui-impeller-windows"
                                                         "ui-impeller-windows.mp4")))
  "Make the video at PATH with the ffmpeg on the path: the same script as MAIN's, with the same
checks. Signals an error when a check or ffmpeg fails."
  (setf *checks* 0 *mismatches* 0)
  (quiet-log)
  (let* ((states (let ((*film* (make-instance 'film)) (*standard-output* (make-broadcast-stream)))
                   (play)
                   (mapcar #'first (film-panels *film*))))
         (panels (draw-panels states))
         (scale (/ (image:image-width (cdr (first panels))) +film-width+))
         (frames (progn (stop-on-mismatch)
                        (setf *checks* 0)
                        (call-with-film path panels scale #'play))))
    (stop-on-mismatch)
    (out "~%~a: ~d frames of ~d by ~d, ~d a second; ~d panels; ~d checks" (file-namestring path) frames
         +film-width+ +film-height+ +frames-per-second+ (length panels) *checks*)
    (values)))
