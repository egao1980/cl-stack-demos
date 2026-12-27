(defpackage #:harness-demos-ui-miser/window
  (:use #:cl)
  (:local-nicknames (#:ui #:ui-protocol) (#:demo #:harness-demos-ui-miser) (#:backend #:ui-backend-impeller)
                    (#:core #:ui-backend-rendered) (#:image #:image-protocol))
  (:export #:run-window))

(in-package #:harness-demos-ui-miser/window)

;;;; The program in a window that stays hidden. This thread is the UI thread.

(defun milliseconds (since)
  (round (* 1000 (- (get-internal-real-time) since)) internal-time-units-per-second))

(defun settle (run backend)
  (loop repeat 200
        while (ui:ui-run-live-p run)
        while (or (plusp (ui:ui-run-step run)) (ui:backend-wait backend run 0))))

(defun save (picture file)
  (with-open-file (out file :direction :output :if-exists :supersede :element-type '(unsigned-byte 8))
    (write-sequence (image:encode-image picture :png) out)))

(defun click (run backend key-path)
  (destructuring-bind (x y width height) (core:rendered-visible-rectangle run key-path)
    (let ((x (+ x (/ width 2))) (y (+ y (/ height 2))))
      (core:rendered-input run (list :pointer-move :x x :y y))
      (core:rendered-input run (list :pointer-down :x x :y y :button :left :modifiers '()))
      (core:rendered-input run (list :pointer-up :x x :y y :button :left :modifiers '()))
      (settle run backend))))

(defun show (name width height presses directory)
  (let* ((backend (backend:make-impeller-backend :visible nil :width width :height height :scheme :light))
         (run (ui:make-ui-run (make-instance 'demo:energy) backend :name "energy" :agent-access :act)))
    (unwind-protect
         (progn
           (ui:ui-run-start run)
           (settle run backend)
           (cons name
                 (loop with hour = demo:+first-hour+
                       for i from 1 to presses
                       collect (let ((start (get-internal-real-time)))
                                 (click run backend '("main" "next"))
                                 (setf hour (mod (1+ hour) 24))
                                 (unless (search (demo:reading hour) (prin1-to-string (core:rendered-draw-list run)))
                                   (error "The window does not show ~s." (demo:reading hour)))
                                 (milliseconds start))
                       do (save (ui:ui-capture (core:rendered-window run) :run run)
                                (merge-pathnames (format nil "window-~(~a~)-~2,'0d.png" name i) directory)))))
      (when (ui:ui-run-live-p run)
        (ui:ui-stop run)
        (ui:ui-run-step run))
      (ui:backend-stop backend))))

(defun run-window (&key (directory (asdf:system-relative-pathname "harness-demos-ui-miser" "pictures/")) (presses 6))
  "Show the program in a hidden window of every size and click the button. The pictures
window-SIZE-N.png in DIRECTORY show it after each click. -> ((SIZE milliseconds-of-each-click) ...)"
  (loop for (name width height) in (demo:sizes)
        collect (show name width height presses directory)))
