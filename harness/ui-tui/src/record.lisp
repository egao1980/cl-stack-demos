(defpackage #:harness-demos-ui-tui.record
  (:use #:cl)
  (:local-nicknames (#:demo #:harness-demos-ui-tui)
                    (#:ui #:stack-ui)
                    (#:uit #:ui-backend-tui)
                    (#:tui #:tui-protocol)
                    (#:tp #:stack-terminal)
                    (#:browser #:stack-browser)
                    (#:film #:stack-browser/record))
  (:export #:record))

(in-package #:harness-demos-ui-tui.record)

;;;; The file desk as a film: the cells the backend draws (UI-TUI-DRAW) after each step
;;;; of the script, painted by a headless browser and joined by ffmpeg. No terminal
;;;; window is opened. Needs Chrome or Chromium, and ffmpeg.

(defparameter *step-seconds* 2)
(defparameter *width* 800)
(defparameter *height* 460)
(defparameter *ink* "#ededf0")
(defparameter *paper* "#111114")

(defun recording-file (name)
  (asdf:system-relative-pathname "harness-demos-ui-tui" (format nil "recordings/~a" name)))

(defun cell-css (style)
  (let ((ink *ink*) (paper *paper*))
    (when (tp:style-inverse style) (rotatef ink paper))
    (format nil "color:~a;background:~a~:[~;;font-weight:bold~]~:[~;;opacity:.55~]~:[~;;text-decoration:underline~]"
            ink paper (tp:style-bold style) (tp:style-faint style) (tp:style-underline style))))

(defun screen-html (run)
  "The cells of RUN's screen, a span each."
  (let* ((backend (ui:ui-run-backend run))
         (canvas (tui:make-canvas (uit:ui-tui-backend-cols backend)
                                  (uit:ui-tui-backend-rows backend))))
    (uit:ui-tui-draw run canvas)
    (with-output-to-string (out)
      (dotimes (y (tui:canvas-rows canvas))
        (dotimes (x (tui:canvas-cols canvas))
          (let ((cell (tui:canvas-cell canvas x y)))
            (unless (eql 0 (tp:cell-width cell))
              (let ((text (tp:cell-text cell)))
                (format out "<span style=\"~a\">~a</span>" (cell-css (tp:cell-style cell))
                        (html-protocol:escape-text (if (plusp (length text)) text " ")))))))
        (terpri out)))))

(defun page (label screen)
  (format nil "<!doctype html><meta charset=\"utf-8\"><style>html,body{margin:0;height:100%;background:~a}p{margin:0;padding:12px 20px;color:#111114;background:#e0b060;font:18px/1.4 Helvetica,Arial,sans-serif}pre{margin:0;padding:18px 20px;font:20px/26px Menlo,Consolas,monospace}span{display:inline-block;width:11px;height:26px;vertical-align:top}</style><p>~a</p><pre>~a</pre>"
          *paper* (html-protocol:escape-text label) screen))

(defun screens ()
  "(label . html) after each step."
  (let ((run (demo:start-file-desk))
        (screens '()))
    (unwind-protect
         (demo:play-file-desk run (lambda (label events)
                                    (declare (ignore events))
                                    (push (cons label (screen-html run)) screens)))
      (ui:ui-stop run))
    (nreverse screens)))

(defun file-url (path)
  (format nil "file:///~a" (string-left-trim "/" (substitute #\/ #\\ (uiop:native-namestring path)))))

(defun write-frame (chrome html index screen)
  (with-open-file (out html :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string (page (first screen) (rest screen)) out))
  (browser:navigate chrome (file-url html))
  (let ((frame (recording-file (format nil "frame-~2,'0d.png" index))))
    (with-open-file (out frame :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
      (write-sequence (browser:screenshot chrome) out))
    frame))

(defun record ()
  "Play the script and film it into recordings/file-desk.mp4."
  (let ((frames '())
        (html (ensure-directories-exist (recording-file "screen.html")))
        (chrome (browser:launch-browser
                 :args (list
                        ;; the page may be up to 90 pixels lower than the window
                        (format nil "--window-size=~d,~d" (+ *width* 40) (+ *height* 100))
                             "--hide-scrollbars"))))
    (unwind-protect
         (loop for screen in (screens)
               for index from 0
               do (push (write-frame chrome html index screen) frames))
      (browser:close-browser chrome))
    (film:run-ffmpeg
     (list "-y" "-loglevel" "error" "-framerate" (format nil "1/~d" *step-seconds*)
           "-start_number" "0"
           "-i" (format nil "~aframe-%02d.png" (uiop:native-namestring (recording-file "")))
           "-vf" (format nil "crop=~d:~d:0:0,tpad=stop_mode=clone:stop=1,fps=30,format=yuv420p"
                         *width* *height*)
           "-c:v" "libx264" "-movflags" "+faststart"
           (uiop:native-namestring (recording-file "file-desk.mp4"))))
    (mapc #'delete-file (cons html frames))
    (format t "recordings/file-desk.mp4~%")))
