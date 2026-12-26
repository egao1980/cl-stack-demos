;;;; The pty session of the demo as a film: one frame per step, drawn from the
;;;; emulator's cells by a headless browser. Needs Chrome or Chromium and ffmpeg.

(defpackage #:harness-demos-tui-loop.record
  (:use #:cl)
  (:local-nicknames (#:demo #:harness-demos-tui-loop)
                    (#:tp #:stack-terminal)
                    (#:browser #:stack-browser)
                    (#:film #:stack-browser/record))
  (:export #:record))

(in-package #:harness-demos-tui-loop.record)

(defparameter *step-seconds* 2)
(defparameter *palette* #("#111114" "#e06c75" "#7ec07a" "#e0b060" "#6a9fe0" "#c080d0" "#56b6c2" "#ededf0"))

(defun recording-file (name)
  (asdf:system-relative-pathname "harness-demos-tui-loop" (format nil "recording/~A" name)))

(defun css-color (color default)
  (cond ((tp:rgb-p color)
         (format nil "rgb(~D,~D,~D)" (tp:rgb-r color) (tp:rgb-g color) (tp:rgb-b color)))
        ((and (integerp color) (< color (length *palette*))) (aref *palette* color))
        (t default)))

(defun cell-css (style)
  (let ((ink (css-color (tp:style-foreground style) "#ededf0"))
        (paper (css-color (tp:style-background style) "#111114")))
    (when (tp:style-inverse style) (rotatef ink paper))
    (format nil "color:~A;background:~A~:[~;;font-weight:bold~]~:[~;;opacity:.55~]"
            ink paper (tp:style-bold style) (tp:style-faint style))))

(defun screen-html (snapshot)
  (with-output-to-string (out)
    (loop for row across (getf snapshot :cells)
          do (loop for cell across row
                   for text = (tp:cell-text cell)
                   unless (eql 0 (tp:cell-width cell))
                     do (format out "<span style=\"~A\">~A</span>" (cell-css (tp:cell-style cell))
                                (html-protocol:escape-text
                                 (if (plusp (length text)) text " "))))
             (terpri out))))

(defun page (label snapshot)
  (format nil "<!doctype html><meta charset=\"utf-8\"><style>html,body{margin:0;height:100%;background:#111114}p{margin:0;padding:12px 20px;color:#111114;background:#e0b060;font:17px/1.4 Helvetica,Arial,sans-serif}pre{margin:0;padding:14px 20px;font:17px/21px Menlo,Consolas,monospace}span{display:inline-block;height:21px;vertical-align:top}</style><p>~A</p><pre>~A</pre>"
          (html-protocol:escape-text label) (screen-html snapshot)))

(defun record ()
  "Play the session and film it into recording/tui-loop.mp4."
  (let ((steps '()))
    (demo:desk-session (lambda (label terminal)
                         (push (cons label (tp:terminal-snapshot terminal)) steps)))
    (uiop:with-temporary-file (:pathname html :type "html")
      (let ((chrome (browser:launch-browser :args '("--window-size=800,580" "--hide-scrollbars"))))
        (unwind-protect
             (loop for (label . snapshot) in (nreverse steps)
                   for index from 0
                   for frame = (recording-file (format nil "frame-~2,'0D.png" index))
                   do (ensure-directories-exist frame)
                      (with-open-file (out html :direction :output :if-exists :supersede
                                                :external-format :utf-8)
                        (write-string (page label snapshot) out))
                      (browser:navigate chrome (format nil "file://~A" (uiop:native-namestring html)))
                      (with-open-file (out frame :direction :output :if-exists :supersede
                                                 :element-type '(unsigned-byte 8))
                        (write-sequence (browser:screenshot chrome) out)))
          (browser:close-browser chrome))))
    (film:run-ffmpeg
     (list "-y" "-loglevel" "error" "-framerate" (format nil "1/~D" *step-seconds*)
           "-i" (uiop:native-namestring (recording-file "frame-%02d.png"))
           "-vf" "pad=ceil(iw/2)*2:ceil(ih/2)*2,fps=10,format=yuv420p" "-movflags" "+faststart"
           (uiop:native-namestring (recording-file "tui-loop.mp4"))))
    (dolist (file (uiop:directory-files (recording-file "")))
      (when (equal "png" (pathname-type file)) (delete-file file)))
    (recording-file "tui-loop.mp4")))
