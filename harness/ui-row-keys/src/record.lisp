(defpackage #:harness-demos-ui-row-keys.record
  (:use #:cl)
  (:local-nicknames (#:demo #:harness-demos-ui-row-keys)
                    (#:ui #:stack-ui)
                    (#:tui #:ui-backend-tui)
                    (#:browser #:stack-browser)
                    (#:film #:stack-browser/record))
  (:export #:record))

(in-package #:harness-demos-ui-row-keys.record)

;;;; The script on a virtual terminal: the screen after each step, drawn by a headless
;;;; browser (Chrome or Chromium) and joined by ffmpeg.

(defparameter *step-seconds* 3)
(defparameter *width* 760)
(defparameter *height* 620)

(defun recording-file (name)
  (ensure-directories-exist
   (asdf:system-relative-pathname "harness-demos-ui-row-keys"
                                  (format nil "recordings/~a" name))))

(defun page (label rows)
  (format nil "<!doctype html><meta charset=\"utf-8\"><style>html,body{margin:0;height:100%;background:#111114}p{margin:0;padding:12px 24px;color:#111114;background:#e0b060;font:20px/1.4 Helvetica,Arial,sans-serif}pre{margin:0;padding:16px 24px;color:#ededf0;font:18px/1.3 Menlo,Consolas,monospace}</style><p>~a</p><pre>~a</pre>"
          (html-protocol:escape-text label)
          (html-protocol:escape-text (format nil "~{~a~%~}" rows))))

(defun screens ()
  "(label . rows) after each step."
  (let ((run (ui:make-ui-run (make-instance 'demo:staff)
                             (tui:make-ui-tui-backend :cols 60 :rows 22 :clock :virtual)
                             :name "staff"))
        (screens '()))
    (ui:ui-run-start run)
    (ui:ui-run-step run)
    (unwind-protect
         (demo:play run (lambda (label)
                          (push (cons label (tui:ui-tui-screen run)) screens)))
      (ui:ui-stop run))
    (nreverse screens)))

(defun write-frame (chrome html index screen)
  (with-open-file (out html :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string (page (first screen) (rest screen)) out))
  (browser:navigate chrome (format nil "file:///~a" (string-left-trim "/" (substitute #\/ #\\ (uiop:native-namestring html)))))
  (let ((frame (recording-file (format nil "frame-~2,'0d.png" index))))
    (with-open-file (out frame :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
      (write-sequence (browser:screenshot chrome) out))
    frame))

(defun record ()
  "Play the script and film it into recordings/row-keys.mp4."
  (let ((frames '())
        (html (recording-file "screen.html")))
    (let ((chrome (browser:launch-browser
                   :args (list (format nil "--window-size=~d,~d" *width* *height*)
                               "--hide-scrollbars"))))
      (unwind-protect
           (loop for screen in (screens)
                 for index from 0
                 do (push (write-frame chrome html index screen) frames))
        (browser:close-browser chrome)))
    (film:run-ffmpeg
     (list "-y" "-loglevel" "error" "-framerate" (format nil "1/~d" *step-seconds*)
           "-start_number" "0"
           "-i" (format nil "~aframe-%02d.png" (uiop:native-namestring (recording-file "")))
           "-vf" (format nil "scale=~d:~d:force_original_aspect_ratio=decrease,pad=~d:~d:0:0:color=0x111114,tpad=stop_mode=clone:stop=1,fps=30,format=yuv420p"
                         *width* *height* *width* *height*)
           "-c:v" "libx264" "-movflags" "+faststart"
           (uiop:native-namestring (recording-file "row-keys.mp4"))))
    (mapc #'delete-file (cons html frames))
    (format t "recordings/row-keys.mp4~%")))
