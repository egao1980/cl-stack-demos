(defpackage #:harness-demos-ui-hello-world.record
  (:use #:cl)
  (:local-nicknames (#:hello #:harness-demos-ui-hello-world)
                    (#:ui #:stack-ui)
                    (#:tui #:ui-backend-tui)
                    (#:webview #:stack-ui-webview)
                    (#:iup #:ui-backend-iup)
                    (#:iup-native #:cl-stack-iup)
                    (#:browser #:stack-browser)
                    (#:film #:stack-browser/record)
                    (#:process #:process-protocol)
                    (#:log #:stack-log))
  (:export #:record #:main))

(in-package #:harness-demos-ui-hello-world.record)

;;;; Films of the tour's script on the three backends that show something. This
;;;; is a system of its own (harness-demos-ui-hello-world/record): the greeter
;;;; does not need a browser or ffmpeg, the recorder does.
;;;;
;;;;   terminal   the screen after each step, drawn by a headless browser
;;;;   web page   the page, filmed in a headless browser while the script runs
;;;;   native     the window after each step, captured by its window number

(defparameter *step-seconds* 1.3 "How long one step stays on screen.")

(defun recording-file (name)
  (let ((file (merge-pathnames name (asdf:system-relative-pathname
                                     "harness-demos-ui-hello-world" "recordings/"))))
    (ensure-directories-exist file)
    file))

(defun write-file (file content)
  "CONTENT, a string or octets, as FILE."
  (if (stringp content)
      (with-open-file (stream file :direction :output :if-exists :supersede
                                   :external-format :utf-8)
        (write-string content stream))
      (with-open-file (stream file :direction :output :if-exists :supersede
                                   :element-type '(unsigned-byte 8))
        (write-sequence content stream)))
  file)

(defun frame-file (name index)
  (recording-file (format nil "frames/~a-~2,'0d.png" name index)))

(defun frames-to-film (name width height &key (background "white"))
  "The frames NAME-00.png ... as recordings/NAME.mp4: each held *STEP-SECONDS*,
centred on a canvas of WIDTH x HEIGHT pixels in the colour BACKGROUND."
  (film:run-ffmpeg
   (list "-y" "-loglevel" "error"
         "-framerate" (format nil "~,4f" (/ 1 *step-seconds*))
         "-start_number" "0"
         "-i" (format nil "~a~a-%02d.png" (namestring (recording-file "frames/")) name)
         "-vf" (format nil "scale=~d:~d:force_original_aspect_ratio=decrease,pad=~d:~d:(ow-iw)/2:(oh-ih)/2:color=~a,fps=30,format=yuv420p"
                       width height width height background)
         "-movflags" "+faststart"
         (namestring (recording-file (format nil "~a.mp4" name)))))
  (format t "  recordings/~a.mp4~%" name))

(defun call-with-browser (function width height)
  "Call FUNCTION with a headless browser whose window is WIDTH x HEIGHT."
  (let ((chrome (browser:launch-browser
                 :args (list (format nil "--window-size=~d,~d" width height)
                             "--hide-scrollbars"))))
    (unwind-protect (funcall function chrome)
      (browser:close-browser chrome))))

;;; Terminal ------------------------------------------------------------------------

(defun screen-page (rows)
  "A terminal screen as a page."
  (format nil "<!doctype html><meta charset=\"utf-8\"><style>html,body{margin:0;height:100%;background:#111114}pre{margin:0;padding:28px 32px;color:#ededf0;font:22px/1.35 Menlo,Consolas,monospace}</style><pre>~a</pre>"
          (html-protocol:escape-text (format nil "~{~a~%~}" rows))))

(defun record-terminal ()
  (let ((run (hello:make-stepped-run :tui))
        (screens '()))
    (unwind-protect
         (hello:script run :stacked
                       :after-step (lambda (label)
                                     (declare (ignore label))
                                     (push (tui:ui-tui-screen run) screens)))
      (ui:ui-stop run))
    (call-with-browser
     (lambda (chrome)
       (let ((page (recording-file "frames/screen.html")))
         (loop for rows in (reverse screens)
               for index from 0
               do (write-file page (screen-page rows))
                  (browser:navigate chrome (format nil "file://~a" (namestring page)))
                  (write-file (frame-file "tui" index) (browser:screenshot chrome)))
         (delete-file page)))
     640 360)
    (frames-to-film "tui" 640 360 :background "0x111114")))

;;; Web page ------------------------------------------------------------------------

(defun record-web-page ()
  (let* ((url nil)
         (backend (webview:make-webview-backend :mode :browser
                                                :open (lambda (open-url) (setf url open-url)))))
    (hello:run-with-loop
     :webview :backend backend
     :script (lambda (run)
               (loop repeat 500 until url do (sleep 0.02))
               (call-with-browser
                (lambda (chrome)
                  (browser:navigate chrome url)
                  (loop repeat 500
                        until (eql (webview:webview-backend-views backend) 1)
                        do (sleep 0.02))
                  (let ((recording (film:start-recording chrome :audio nil)))
                    (unwind-protect
                         (progn
                           (hello:script run :one-row
                                         :after-step (lambda (label)
                                                       (declare (ignore label))
                                                       (sleep *step-seconds*)))
                           (film:stop-recording recording)
                           (film:write-video recording (recording-file "webview.mp4"))
                           (format t "  recordings/webview.mp4~%"))
                      (film:discard-recording recording))))
                760 360)))))

;;; Native widgets ----------------------------------------------------------------------

(defun window-number (run)
  "The window server's number of the greeter's native window (macOS), or NIL."
  #+darwin
  (ui:ui-call
   (lambda ()
     (let* ((handle (iup:iup-native-handle run '("hello")))
            (window (and handle (iup-native:iup-attribute-pointer handle "WID"))))
       (and window
            (not (cffi:null-pointer-p window))
            (cffi:foreign-funcall "objc_msgSend" :pointer window
                                  :pointer (cffi:foreign-funcall "sel_registerName"
                                                                 :string "windowNumber" :pointer)
                                  :long))))
   :run run :wait t)
  #-darwin
  (progn run nil))

(defun record-native ()
  "Call it on the process's main thread."
  (let ((frames 0))
    (hello:run-with-loop
     :iup
     :script (lambda (run)
               (let ((number (window-number run)))
                 (hello:script
                  run :one-row
                  :after-step (lambda (label)
                                (declare (ignore label))
                                (when number
                                  (sleep 0.4)
                                  ;; Only this window, whatever is in front of it.
                                  (process:run (list "screencapture" "-x" "-o" "-l"
                                                     (princ-to-string number)
                                                     (namestring (frame-file "iup" frames)))
                                               :backend (process-backend-uiop:make-uiop-process-backend))
                                  (incf frames)))))))
    (if (plusp frames)
        (frames-to-film "iup" 900 520)
        (format t "  no window capture on this system: no iup.mp4~%"))))

;;; All three ---------------------------------------------------------------------------

(defun films-page ()
  (write-file
   (recording-file "index.html")
   "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>Hello: one greeter, three displays</title><style>body{font:15px/1.5 system-ui,sans-serif;margin:2rem auto;max-width:1100px;padding:0 1rem;color:#18181b;background:#fff}h1{font-size:1.4rem}.films{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:1.25rem}figure{margin:0}video{width:100%;border:1px solid #e3e3e7;border-radius:8px}figcaption{font-size:.9rem;margin-top:.4rem;color:#6b6b76}@media(prefers-color-scheme:dark){body{background:#111114;color:#ededf0}video{border-color:#2a2a31}figcaption{color:#9c9ca8}}</style></head><body><h1>Hello: one greeter, three displays</h1><p>The same program and the same seven steps. A rule gives the form one row where the display reports 60 columns or more; in the sixth step the display reports 20 and the form is stacked.</p><div class=\"films\"><figure><video src=\"tui.mp4\" controls muted loop playsinline></video><figcaption>Terminal, 40 cells: stacked from the start.</figcaption></figure><figure><video src=\"webview.mp4\" controls muted loop playsinline></video><figcaption>Web page, 100 columns: one row, then stacked.</figcaption></figure><figure><video src=\"iup.mp4\" controls muted loop playsinline></video><figcaption>Native widgets, 80 columns: one row, then stacked.</figcaption></figure></div></body></html>"))

(defclass quiet-log (log:log-backend) ())

(defmethod log:backend-log ((backend quiet-log) level logger-name message &key fields layout format)
  (declare (ignore level logger-name message fields layout format))
  nil)

(defun record ()
  "Film the script on the terminal, the web page and native widgets into
recordings/. Needs Chrome or Chromium and ffmpeg. Call it on the process's main
thread."
  (let ((log:*log-backend* (make-instance 'quiet-log))
        (log:*log-async* nil))
    (format t "terminal~%")
    (record-terminal)
    (format t "web page~%")
    (record-web-page)
    (format t "native widgets~%")
    (record-native)
    (films-page)
    (format t "recordings/index.html~%")))

(defun main ()
  (record)
  (uiop:quit 0))
