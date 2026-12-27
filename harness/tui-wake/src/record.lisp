;;;; The first session of the demo as a film, at its own speed: a frame for every
;;;; change of the screen, drawn as HTML in a headless browser. Each step's
;;;; caption holds for *STEP-SECONDS* first.

(defpackage #:harness-demos-tui-wake.record
  (:use #:cl)
  (:local-nicknames (#:demo #:harness-demos-tui-wake)
                    (#:tp #:stack-terminal)
                    (#:browser #:stack-browser)
                    (#:film #:stack-browser/record))
  (:export #:record))

(in-package #:harness-demos-tui-wake.record)

(defparameter *step-seconds* 3)

(defun recording-file (name)
  (asdf:system-relative-pathname "harness-demos-tui-wake" (format nil "recording/~A" name)))

(defun lines (terminal)
  (coerce (getf (tp:terminal-snapshot terminal :cells nil) :lines) 'list))

(defun page (caption lines)
  (format nil "<!doctype html><meta charset=\"utf-8\"><style>html,body{margin:0;height:100%;background:#111114}p{margin:0;padding:12px 20px;color:#111114;background:#e0b060;font:17px/1.4 Helvetica,Arial,sans-serif}pre{margin:0;padding:14px 20px;color:#ededf0;font:17px/21px Consolas,Menlo,monospace}</style><p>~A</p><pre>~{~A~%~}</pre>"
          (html-protocol:escape-text caption) (mapcar #'html-protocol:escape-text lines)))

(defun film-frames ()
  "Play the session. → a list of (caption lines seconds)."
  (let ((frames '()) (caption "") (last-change nil))
    (flet ((now () (/ (get-internal-real-time) internal-time-units-per-second)))
      (uiop:with-temporary-file (:pathname file)
        (demo:crawler-session
         (uiop:native-namestring file)
         (lambda (label terminal)
           (setf caption label)
           (push (list caption (lines terminal) *step-seconds*) frames)
           (setf last-change nil))
         :crawls t
         :after-change (lambda (terminal)
                         (unless (string= caption "")
                           (when last-change
                             (setf (third (first frames)) (min 1 (- (now) last-change))))
                           (push (list caption (lines terminal) 1/25) frames)
                           (setf last-change (now)))))))
    (nreverse frames)))

(defun record ()
  "Play the session and film it into recording/tui-wake.mp4."
  (let ((list-file (recording-file "frames.txt"))
        (frames (film-frames)))
    (ensure-directories-exist list-file)
    (uiop:with-temporary-file (:pathname html :type "html")
      (let ((chrome (browser:launch-browser :args '("--window-size=700,460" "--hide-scrollbars"))))
        (unwind-protect
             (with-open-file (list-out list-file :direction :output :if-exists :supersede)
               (loop for (caption lines seconds) in frames
                     for index from 0
                     for name = (format nil "frame-~3,'0D.png" index)
                     do (with-open-file (out html :direction :output :if-exists :supersede
                                                  :external-format :utf-8)
                          (write-string (page caption lines) out))
                        (browser:navigate chrome (format nil "file:///~A" (string-left-trim "/" (namestring html))))
                        (with-open-file (out (recording-file name) :direction :output :if-exists :supersede
                                                                   :element-type '(unsigned-byte 8))
                          (write-sequence (browser:screenshot chrome) out))
                        (format list-out "file '~A'~%duration ~,3F~%" name seconds)
                        (when (= index (1- (length frames)))
                          ;; ffmpeg ignores the last duration, so the last picture is named twice.
                          (format list-out "file '~A'~%" name))))
          (browser:close-browser chrome))))
    (film:run-ffmpeg
     (list "-y" "-loglevel" "error" "-f" "concat" "-i" (uiop:native-namestring list-file)
           "-vf" "pad=ceil(iw/2)*2:ceil(ih/2)*2,fps=25,format=yuv420p" "-c:v" "libx264"
           "-movflags" "+faststart"
           (uiop:native-namestring (recording-file "tui-wake.mp4"))))
    (dolist (file (uiop:directory-files (recording-file "")))
      (unless (equal "mp4" (pathname-type file)) (delete-file file)))
    (recording-file "tui-wake.mp4")))
