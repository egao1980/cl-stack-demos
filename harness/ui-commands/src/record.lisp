(defpackage #:harness-demos-ui-commands.record
  (:use #:cl)
  (:local-nicknames (#:demo #:harness-demos-ui-commands)
                    (#:ui #:stack-ui)
                    (#:uit #:ui-backend-tui)
                    (#:tui #:tui-protocol)
                    (#:tp #:stack-terminal)
                    (#:browser #:stack-browser)
                    (#:film #:stack-browser/record))
  (:export #:record))

(in-package #:harness-demos-ui-commands.record)

;;;; The script as a film: the cells the backend draws (UI-TUI-DRAW) after each step,
;;;; painted by a headless browser and joined by ffmpeg. No terminal window is opened.
;;;; Needs Chrome or Chromium, and ffmpeg.

(defparameter *width* 800)
(defparameter *height* 520)
(defparameter *row* 23 "The height of a row in pixels.")
(defparameter *ink* "#ededf0")
(defparameter *paper* "#111114")

(defun recording-file (name)
  (asdf:system-relative-pathname "harness-demos-ui-commands" (format nil "recordings/~a" name)))

(defun cell-css (style)
  (let ((ink *ink*) (paper *paper*))
    (when (tp:style-inverse style) (rotatef ink paper))
    (format nil "color:~a;background:~a~:[~;;font-weight:bold~]~:[~;;opacity:.45~]~:[~;;text-decoration:underline~]"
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
            (unless (eq :spacer (tp:cell-width cell))
              (let ((text (tp:cell-text cell)))
                (format out "<span~@[ class=wide~*~] style=\"~a\">~a</span>"
                        (eq :wide (tp:cell-width cell)) (cell-css (tp:cell-style cell))
                        (html-protocol:escape-text (if (plusp (length text)) text " ")))))))
        (terpri out)))))

(defun page (label told screen)
  "The caption, amber for a step of the person and blue for one of the agent, what the agent
was told, and the screen."
  (format nil "<!doctype html><meta charset=\"utf-8\"><style>html,body{margin:0;height:100%;background:~a}p{margin:0;padding:12px 20px;height:50px;color:#111114;background:~a;font:18px/1.4 Helvetica,Arial,sans-serif}pre{display:inline-block;margin:14px 28px;padding:4px 6px;border:1px solid #3a3a44;font:20px/~dpx Menlo,Consolas,monospace}span{display:inline-block;width:11px;height:~:*~dpx;vertical-align:top}.wide{width:22px}code{font:16px/1.4 Menlo,Consolas,monospace}</style><p>~a~@[<br><code>=&gt; ~a</code>~]</p><pre>~a</pre>"
          *paper* (if (search "agent" label) "#8ab8e8" "#e0b060") *row*
          (html-protocol:escape-text label)
          (and told (html-protocol:escape-text
                     (if (consp told) (second told) (format nil "~(~s~)" told))))
          screen))

(defun screens (play)
  "((page . seconds) ...): the script PLAY, a page for each step."
  (let ((run (demo:start-notes))
        (pages '()))
    (unwind-protect
         (funcall play run (lambda (label told)
                             (push (cons (page label told (screen-html run))
                                         ;; about 20 characters a second, and a look
                                         (+ 0.7 (/ (length label) 50.0)))
                                   pages)))
      (ui:ui-stop run))
    (nreverse pages)))

(defun file-url (path)
  (format nil "file:///~a" (string-left-trim "/" (substitute #\/ #\\ (uiop:native-namestring path)))))

(defun write-frame (chrome html index page)
  (with-open-file (out html :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string page out))
  (browser:navigate chrome (file-url html))
  (let ((frame (recording-file (format nil "frame-~3,'0d.png" index))))
    (with-open-file (out frame :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
      (write-sequence (browser:screenshot chrome) out))
    frame))

(defun film (chrome name screens)
  "SCREENS, ((page . seconds) ...), as recordings/NAME."
  (let* ((html (ensure-directories-exist (recording-file "screen.html")))
         (list (recording-file "frames.txt"))
         (frames (loop for (page) in screens
                       for index from 0
                       collect (write-frame chrome html index page))))
    (with-open-file (out list :direction :output :if-exists :supersede)
      (loop for frame in frames
            for (nil . seconds) in screens
            do (format out "file '~a'~%duration ~,3f~%" (file-namestring frame) seconds))
      ;; ffmpeg's list wants the last picture twice
      (format out "file '~a'~%" (file-namestring (first (last frames)))))
    (film:run-ffmpeg
     (list "-y" "-loglevel" "error" "-f" "concat" "-i" (uiop:native-namestring list)
           "-vf" (format nil "crop=~d:~d:0:0,fps=30,format=yuv420p" *width* *height*)
           "-c:v" "libx264" "-movflags" "+faststart"
           (uiop:native-namestring (recording-file name))))
    (mapc #'delete-file (list* html list frames))
    (format t "recordings/~a~%" name)))

(defun record ()
  "Film the two scripts into recordings/palette.mp4 and recordings/filling-in.mp4."
  (let ((chrome (browser:launch-browser
                 :args (list
                        ;; the page may be up to 90 pixels lower than the window
                        (format nil "--window-size=~d,~d" (+ *width* 40) (+ *height* 100))
                        "--hide-scrollbars"))))
    (unwind-protect
         (progn (film chrome "palette.mp4" (screens #'demo:play-script))
           (film chrome "filling-in.mp4" (screens #'demo:play-filling)))
      (browser:close-browser chrome))))
