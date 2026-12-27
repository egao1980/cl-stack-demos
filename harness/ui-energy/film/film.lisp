(in-package #:harness-demos-ui-energy/stage)

;;;; The film: the page at the left, the window at the right, what happens above them. Every picture is
;;;; one that a view gave after the step it shows; a hand at a control is a ring around it.

(defconstant +film-width+ 1920)
(defconstant +film-height+ 1080)
(defconstant +head+ 70 "The height of the line of text.")
(defconstant +margin+ 10)
(defconstant +page-width+ 1180)
(defconstant +stills-per-second+ 4 "The film is made of stills; ffmpeg repeats them.")

(defclass caption () ()
  (:documentation "What happens, in a window of its own that is never shown."))

(defmethod ui:ui-init ((program caption)) "")
(defmethod ui:ui-update ((program caption) model message) (second message))
(defmethod ui:ui-view ((program caption) model)
  (ui:window (list (ui:heading model :key "text")) :title "Caption" :key "main"))

(defun caption-picture (text scheme)
  "TEXT as a strip as wide as the film and +HEAD+ high."
  (let* ((backend (impeller:make-impeller-backend :visible nil :width 1280 :height 72 :scheme scheme
                                                  :theme (app:theme)))
         (run (ui:make-ui-run (make-instance 'caption) backend :name "caption")))
    (ui:ui-run-start run)
    (unwind-protect
         (progn (ui:ui-send (list :text text) run)
           (loop repeat 3 do (ui:ui-run-step run) (ui:ui-run-wait run 1/50))
           (let ((picture (image:fit-image (ui:ui-capture '("main") :run run)
                                           :max-width +film-width+ :enlarge t)))
             ;; Without the space that a window keeps above and below its contents.
             (image:crop-image picture 0 (floor (- (image:image-height picture) +head+) 2) +film-width+ +head+)))
      (ui:ui-stop run)
      (ui:ui-run-step run)
      (ui:backend-stop backend))))

(defun solid (width height red green blue)
  (let ((pixels (make-array (* 4 width height) :element-type '(unsigned-byte 8))))
    (loop for start below (length pixels) by 4
          do (replace pixels (list red green blue 255) :start1 start))
    (image:make-image :width width :height height :pixels pixels)))

(defun ring (picture place)
  "PICTURE with a frame around PLACE, (X Y WIDTH HEIGHT) in its pixels."
  (destructuring-bind (x y width height) (mapcar #'round place)
    (let* ((line (if (< (image:image-width picture) 1300) 6 10)) ; the window has more pixels and is shown smaller
           (gap (+ line 3))
           (x (- x gap)) (y (- y gap)) (width (+ width (* 2 gap))) (height (+ height (* 2 gap))))
      (dolist (bar (list (list x y width line) (list x (+ y height (- line)) width line)
                         (list x y line height) (list (+ x width (- line)) y line height))
                   picture)
        (destructuring-bind (left top wide high) bar
          (setf picture (image:composite-image picture (solid wide high 124 58 237) :x left :y top)))))))

(defun page-place (stage label)
  "Where the control LABEL is in the page, in pixels."
  (coerce (browser:eval-js (stage-browser stage)
                           (format nil "(() => { const e = [...document.querySelectorAll('button, label')]
                                          .find(e => e.textContent.trim().startsWith('~a'));
                                        const r = (e.querySelector('select') || e).getBoundingClientRect();
                                        return [r.x, r.y, r.width, r.height]; })()" label))
          'list))

(defun window-place (stage label)
  "Where the control LABEL is in the window, in pixels."
  (in-window (stage)
    (let ((node (find-if (lambda (node) (and (member (second node) '(:button :combo-box))
                                             (equal label (getf (third node) :label))))
                         (getf (core:rendered-accessibility-tree (window-run stage)) :nodes))))
      (getf (third node) :bounds))))

(defun film-frame (stage head scheme hand label)
  "Both views as they are now below the picture HEAD, with a ring at the control LABEL of the view HAND."
  (let* ((height (- +film-height+ +head+ +margin+))
         (page (image:decode-image (page-picture stage)))
         (window (window-picture stage))
         (frame (if (eq scheme :dark)
                    (solid +film-width+ +film-height+ 40 42 48)
                    (solid +film-width+ +film-height+ 214 218 224))))
    (when label
      (ecase hand
        (:page (setf page (ring page (page-place stage label))))
        (:window (setf window (ring window (window-place stage label))))))
    (setf window (image:fit-image window :max-width (- +film-width+ +page-width+ (* 3 +margin+)) :max-height height)
          frame (image:composite-image frame head :x 0 :y 0)
          frame (image:composite-image frame page :x +margin+ :y +head+)
          frame (image:composite-image frame window :x (+ +page-width+ (* 2 +margin+)) :y +head+))
    (image:image-pixels (image:convert-image frame :rgba))))

(defun ffmpeg-command (path)
  "Raw pictures on its input, the film at PATH."
  (list "ffmpeg" "-y" "-loglevel" "error" "-f" "rawvideo" "-pixel_format" "rgba"
        "-video_size" (format nil "~dx~d" +film-width+ +film-height+)
        "-framerate" (princ-to-string +stills-per-second+) "-i" "-"
        "-r" "24" "-c:v" "libx264" "-pix_fmt" "yuv420p" "-crf" "23" "-preset" "slow"
        "-movflags" "+faststart" (namestring path)))

(defun hour-title (step)
  (format nil "~a to ~a" (energy:clock step) (energy:clock (1+ step))))

(defun shows-p (stage text)
  (and (search text (page-text stage)) (search text (window-text stage))))

(defun page-shows (stage text)
  (wait-until (format nil "both views show ~s" text) (lambda () (shows-p stage text))))

(defun make-film (path)
  "Play the script and make the film at PATH with the ffmpeg on the path -> its seconds."
  (let ((ffmpeg (process:launch (ffmpeg-command path) :input :stream :output :inherit :error-output :inherit
                                                      :element-type :octets))
        (stills 0) (head nil) (scheme nil))
    (labels ((show (stage seconds &key hand label)
               (let ((frame (film-frame stage head scheme hand label)))
                 (dotimes (i (round (* seconds +stills-per-second+)))
                   (write-sequence frame (process:stdin ffmpeg))
                   (incf stills))))
             (say (text) (setf head (caption-picture text scheme)))
             (press (stage hand label &optional (seconds 1))
               (show stage seconds :hand hand :label label)
               (ecase hand (:page (page-press stage label)) (:window (window-press stage label))))
             (part (in-scheme function)
               (setf scheme in-scheme)
               (with-stage (stage :scheme scheme)
                 (page-size stage +page-width+ (- +film-height+ +head+ +margin+) scheme)
                 (funcall function stage)))
             (hours (stage count pressed seen)
               (loop repeat count
                     for next = (1+ (energy:state-step (energy:home-state (stage-home stage))))
                     do (press stage :window "Next hour" pressed)
                        (page-shows stage (hour-title next))
                        (show stage seen)))
             (day (stage)
               (say "One home in a page and in a window. The day passes in both")
               (show stage 3/2)
               (hours stage 3 1/2 3/4)
               (say "Page: the car must be full by 3:00, not 7:00. The window follows")
               (show stage 1 :hand :page :label "Car full by")
               (page-choose stage "3:00")
               (page-shows stage "hours before 3:00")
               (show stage 3)
               (say "The assistant suggests a cheaper plan. It cannot decide")
               (press stage :page "Ask the assistant")
               (page-shows stage "The assistant suggests")
               (show stage 2)
               (say "Window: no. The plan stays as it was, in both")
               (press stage :window "No, keep my plan")
               (wait-until "the question is gone" (lambda () (not (shows-p stage "The assistant suggests"))))
               (show stage 2)
               (say "Window: 7:00 is early enough after all. The page follows")
               (show stage 1 :hand :window :label "Car full by")
               (window-choose stage "7:00")
               (page-shows stage "hours before 7:00")
               (show stage 2))
             (night (stage)
               (say "Evening. The assistant asks again, and now the page says yes")
               (press stage :page "Ask the assistant")
               (page-shows stage "The assistant suggests")
               (show stage 3/2)
               (press stage :page "Use it")
               (page-shows stage "€6.87 saved")
               (show stage 2)
               (say "Night: cheap power from the grid. Morning: the sun again")
               (hours stage 14 1/4 1/2)
               (show stage 3/2)))
      (unwind-protect
           (progn
             (part :light #'day)
             (part :dark (lambda (stage)
                           (energy:tell (stage-home stage) '(:goto 9))
                           (page-shows stage (hour-title 9))
                           (night stage))))
        (close (process:stdin ffmpeg))
        (process:wait ffmpeg)))
    (unless (eql 0 (process:exit-code ffmpeg)) (error "ffmpeg ended with ~a" (process:exit-code ffmpeg)))
    (/ stills +stills-per-second+)))
