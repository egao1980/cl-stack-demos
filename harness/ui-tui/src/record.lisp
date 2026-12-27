(defpackage #:harness-demos-ui-tui.record
  (:use #:cl)
  (:local-nicknames (#:demo #:harness-demos-ui-tui)
                    (#:ui #:stack-ui)
                    (#:uit #:ui-backend-tui)
                    (#:tui #:tui-protocol)
                    (#:tp #:stack-terminal)
                    (#:tt #:tui-backend-terminal)
                    (#:browser #:stack-browser)
                    (#:film #:stack-browser/record))
  (:export #:record))

(in-package #:harness-demos-ui-tui.record)

;;;; Three programs of the demo as films: the cells the backend draws (UI-TUI-DRAW)
;;;; after each step of a script, painted by a headless browser and joined by ffmpeg. No
;;;; terminal window is opened. Needs Chrome or Chromium, and ffmpeg.

(defparameter *step-seconds* 2)
(defparameter *width* 800)
(defparameter *height* 460)

(defparameter *pair-width* 1030 "Of a film of two terminals.")

(defparameter *row* 23 "The height of a row in pixels.")
(defparameter *ink* "#ededf0")
(defparameter *paper* "#111114")

(defun recording-file (name)
  (asdf:system-relative-pathname "harness-demos-ui-tui" (format nil "recordings/~a" name)))

(defun cell-css (style)
  (let ((ink *ink*) (paper *paper*))
    (when (tp:style-inverse style) (rotatef ink paper))
    (format nil "color:~a;background:~a~:[~;;font-weight:bold~]~:[~;;opacity:.55~]~:[~;;text-decoration:underline~]"
            ink paper (tp:style-bold style) (tp:style-faint style) (tp:style-underline style))))

(defun cell-html (cell out)
  (unless (eq :spacer (tp:cell-width cell))
    (let ((text (tp:cell-text cell)))
      (format out "<span~@[ class=wide~*~] style=\"~a\">~a</span>"
              (eq :wide (tp:cell-width cell)) (cell-css (tp:cell-style cell))
              (html-protocol:escape-text (if (plusp (length text)) text " "))))))

(defun screen-html (run)
  "The cells of RUN's screen, a span each."
  (let* ((backend (ui:ui-run-backend run))
         (canvas (tui:make-canvas (uit:ui-tui-backend-cols backend)
                                  (uit:ui-tui-backend-rows backend))))
    (uit:ui-tui-draw run canvas)
    (with-output-to-string (out)
      (dotimes (y (tui:canvas-rows canvas))
        (dotimes (x (tui:canvas-cols canvas))
          (cell-html (tui:canvas-cell canvas x y) out))
        (terpri out)))))

(defun terminal-html (tui)
  "The cells of an in-memory terminal, as its emulator has them."
  (with-output-to-string (out)
    (loop for row across (getf (tt:tui-snapshot tui) :cells)
          do (loop for cell across row do (cell-html cell out))
             (terpri out))))

(defun page (label screens)
  "SCREENS: the html of a screen, or a list of them, drawn side by side."
  (format nil "<!doctype html><meta charset=\"utf-8\"><style>html,body{margin:0;height:100%;background:~a}p{margin:0;padding:12px 20px;color:#111114;background:#e0b060;font:18px/1.4 Helvetica,Arial,sans-serif}pre{display:inline-block;margin:12px 14px;padding:4px 6px;border:1px solid #3a3a44;font:20px/~dpx Menlo,Consolas,monospace}span{display:inline-block;width:11px;height:~:*~dpx;vertical-align:top}.wide{width:22px}</style><p>~a</p>~{<pre>~a</pre>~}"
          *paper* *row* (html-protocol:escape-text label) (uiop:ensure-list screens)))

(defun desk-screens ()
  "((label html . seconds) ...): the file desk after each step."
  (let ((run (demo:start-file-desk))
        (screens '()))
    (unwind-protect
         (demo:play-file-desk run (lambda (label events)
                                    (declare (ignore events))
                                    (push (list* label (screen-html run) *step-seconds*) screens)))
      (ui:ui-stop run))
    (nreverse screens)))

(defun invitation-screens ()
  "An agent edits a text field beside the person."
  (let ((run (demo:start-invitation))
        (screens '()))
    (unwind-protect
         (demo:play-invitation run (lambda (label)
                                     (push (list* label (screen-html run) *step-seconds*) screens)))
      (ui:ui-stop run))
    (nreverse screens)))

(defun approval-screens ()
  "An agent asks to delete folders, a person answers."
  (let ((run (demo:start-housekeeping))
        (screens '()))
    (unwind-protect
         (demo:play-approvals run (lambda (label)
                                    (push (list* label (screen-html run) 5/2) screens)))
      (ui:ui-stop run))
    (nreverse screens)))

(defun reader-screens ()
  "The width goes from 68 columns to 22 and back."
  (let ((run (demo:start-reader :cols 68 :rows 16)))
    (flet ((screen (cols)
             (demo:widen run cols)
             ;; where the form changes, and at both ends, the picture stands longer
             (list* (format nil "~d columns" cols) (screen-html run)
                    (if (member cols '(68 55 33 22)) 3/2 1/4))))
      (unwind-protect
           (append (loop for cols from 68 downto 22 collect (screen cols))
                   (loop for cols from 23 to 68 by 3 collect (screen cols)))
        (ui:ui-stop run)))))

(defun pair-screens ()
  "Ada's terminal on the left, Bo's on the right: one run."
  (let ((pair (demo:start-pair))
        (screens '()))
    (unwind-protect
         (demo:play-pair pair
                         (lambda (label)
                           (push (list* label (list (terminal-html (demo:pair-ada pair))
                                                    (terminal-html (demo:pair-bo pair)))
                                        5/2)
                                 screens)))
      (demo:stop-pair pair))
    (nreverse screens)))

(defun file-url (path)
  (format nil "file:///~a" (string-left-trim "/" (substitute #\/ #\\ (uiop:native-namestring path)))))

(defun write-frame (chrome html index label screen)
  (with-open-file (out html :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string (page label screen) out))
  (browser:navigate chrome (file-url html))
  (let ((frame (recording-file (format nil "frame-~3,'0d.png" index))))
    (with-open-file (out frame :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
      (write-sequence (browser:screenshot chrome) out))
    frame))

(defun film (chrome name screens)
  "SCREENS, ((label html . seconds) ...), as recordings/NAME."
  (let* ((html (ensure-directories-exist (recording-file "screen.html")))
         (list (recording-file "frames.txt"))
         (frames (loop for (label screen) in screens
                       for index from 0
                       collect (write-frame chrome html index label screen))))
    (with-open-file (out list :direction :output :if-exists :supersede)
      (loop for frame in frames
            for (nil nil . seconds) in screens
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

(defun record (&optional (names '("file-desk" "invitation" "reader" "two-terminals" "approval")))
  "Play the scripts NAMES and film them into recordings/."
  (let ((chrome (browser:launch-browser
                 :args (list
                        ;; the page may be up to 90 pixels lower than the window
                        (format nil "--window-size=~d,~d" (+ *pair-width* 40) (+ *height* 100))
                        "--hide-scrollbars"))))
    (unwind-protect
         (loop for (name screens width height)
                 in `(("file-desk" desk-screens ,*width* ,*height*)
                      ("invitation" invitation-screens ,*width* ,*height*)
                      ("reader" reader-screens ,*width* ,*height*)
                      ("two-terminals" pair-screens ,*pair-width* 290)
                      ("approval" approval-screens ,*width* 420))
               when (member name names :test #'string=)
                 do (let ((*width* width) (*height* height))
                      (film chrome (format nil "~a.mp4" name) (funcall screens))))
      (browser:close-browser chrome))))
