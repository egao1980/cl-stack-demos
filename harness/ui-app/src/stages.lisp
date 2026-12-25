(in-package #:harness-demos-ui-app)

;;;; The desk on each backend. Every stage plays *SESSION* with PLAY-SESSION and
;;;; records what its backend shows: tree text, terminal screens, the page of
;;;; the webview backend filmed in a headless browser, PNG frames of the native
;;;; window.

(defparameter *frame-seconds* 1.2
  "How long one step stays on screen in a video.")

;;; Frames and videos --------------------------------------------------------

(defun frame-file (name index)
  (recording-file (format nil "frames/~a-~2,'0d.png" name index)))

(defun read-octets (file)
  (with-open-file (stream file :element-type '(unsigned-byte 8))
    (let ((octets (make-array (file-length stream) :element-type '(unsigned-byte 8))))
      (read-sequence octets stream)
      octets)))

(defun frame-size (file)
  "-> (values width height) of the PNG FILE."
  (let ((picture (image:decode-image (read-octets file))))
    (values (image:image-width picture) (image:image-height picture))))

(defun even-up (n)
  (if (oddp n) (1+ n) n))

(defun frames-to-video (name count output)
  "The frames NAME-00.png ... of recordings/frames/ as an H.264 video, each held
*FRAME-SECONDS*, on a white canvas the size of the largest frame.
-> OUTPUT, or NIL when there is no ffmpeg."
  (let ((width 0) (height 0))
    (dotimes (index count)
      (multiple-value-bind (w h) (frame-size (frame-file name index))
        (setf width (max width w) height (max height h))))
    (setf width (even-up width) height (even-up height))
    (handler-case
        (progn
          (record:run-ffmpeg
           (list "-y" "-loglevel" "error"
                 "-framerate" (format nil "~,4f" (/ 1 *frame-seconds*))
                 "-start_number" "0"
                 "-i" (format nil "~a~a-%02d.png" (namestring (recording-file "frames/")) name)
                 "-vf" (format nil "scale=~d:~d:force_original_aspect_ratio=decrease,pad=~d:~d:(ow-iw)/2:0:color=white,fps=30,format=yuv420p"
                               width height width height)
                 "-movflags" "+faststart" (namestring output)))
          (out "  ~a: ~d frames, ~d x ~d~%" (file-namestring output) count width height)
          output)
      (record:ffmpeg-not-found ()
        (out "  no ffmpeg: the frames stay as PNG files~%")
        nil))))

(defun call-with-chrome (function &key (width 800) (height 1000) (scale 1))
  "Call FUNCTION with a headless browser of that window size. -> its values, or
NIL with a note when no browser is installed."
  (let ((chrome (handler-case
                    (browser:launch-browser
                     :args (list (format nil "--window-size=~d,~d" width height)
                                 (format nil "--force-device-scale-factor=~d" scale)
                                 "--hide-scrollbars"))
                  (browser:browser-error (c)
                    (out "  no browser to film with: ~a~%" (condition-line c))
                    nil))))
    (when chrome
      (unwind-protect (funcall function chrome)
        (browser:close-browser chrome)))))

(defun show-screen (rows &optional (indent "    "))
  "Print text rows inside a frame, so trailing blanks show."
  (let ((width (reduce #'max rows :key #'length :initial-value 0)))
    (out "~a+~a+~%" indent (make-string width :initial-element #\-))
    (dolist (row rows)
      (out "~a|~a~a|~%" indent row (make-string (- width (length row)) :initial-element #\Space)))
    (out "~a+~a+~%" indent (make-string width :initial-element #\-))))

(defun text-lines (text)
  (with-input-from-string (stream text)
    (loop for line = (read-line stream nil) while line collect line)))

(defun frames-text (labels texts)
  "One text file of a session: each step's label, then what was shown."
  (with-output-to-string (stream)
    (loop for label in labels
          for text in texts
          for index from 0
          do (format stream "--- ~d. ~a ---~%~a~%" index label text))))

(defparameter *shown-steps* '(0 6 11 12)
  "The steps whose frame the transcript prints or a stage keeps as a PNG.")

(defparameter *backend-facts*
  '((:headless)
    (:tui :surface "cells" :width 76 :dialogs "modal")
    (:webview :surface "pixels" :width 1000 :dialogs "modal")
    (:iup :surface "pixels" :width 640 :dialogs "modal"))
  "What each backend's display says of itself, for *DESK-VIEW-RULES*. The
headless backend has no surface and no dialogs, and says nothing.")

(defun backend-facts (backend)
  (rest (assoc backend *backend-facts*)))

;;; 1. Headless: the tree as an agent reads it --------------------------------

(defun stage-headless ()
  "-> (values equal-states states)."
  (let ((run (apply #'headless:make-headless-ui (make-desk) :name "desk-headless"
                                                            :agent-access :act (desk-run-options)))
        (labels '()) (texts '()))
    (unwind-protect
         (multiple-value-bind (equal-states states)
             (play-session run :facts (backend-facts :headless)
                               :frame (lambda (index label)
                                        (declare (ignore index))
                                        (push label labels)
                                        (push (desk-text run) texts)))
           (setf labels (nreverse labels) texts (nreverse texts))
           (write-text-file (recording-file "headless.txt") (frames-text labels texts))
           (loop for label in labels
                 for text in texts
                 for index from 0
                 when (member index *shown-steps*)
                   do (out "~%  ~d. ~a~%" index label)
                      (show-screen (text-lines text)))
           (out "~%  headless: ~d of ~d states; recordings/headless.txt~%" equal-states states)
           (values equal-states states))
      (ui:ui-stop run))))

;;; 2. A terminal ------------------------------------------------------------

(defparameter *screen-style*
  "html,body{margin:0;background:#15171c}pre{margin:0;padding:16px 20px;color:#e8e8e3;font:15px/1.3 Menlo,Consolas,'DejaVu Sans Mono',monospace}"
  "How a terminal screen is drawn for its video frame.")

(defun screen-html (rows)
  (format nil "<!doctype html><html><head><meta charset=\"utf-8\"><style>~a</style></head><body><pre>~a</pre></body></html>"
          *screen-style*
          (html-protocol:escape-text (format nil "~{~a~%~}" rows))))

(defun render-screens (name screens)
  "Each of SCREENS (a list of text rows) as a PNG frame, drawn by a headless
browser. -> the number of frames, or NIL without a browser."
  (call-with-chrome
   (lambda (chrome)
     (let ((page (recording-file "frames/screen.html")))
       (loop for rows in screens
             for index from 0
             do (write-text-file page (screen-html rows))
                (browser:navigate chrome (format nil "file://~a" (namestring page)))
                (write-octets-file (frame-file name index) (browser:screenshot chrome)))
       (delete-file page)
       (length screens)))
   :width 760 :height 520 :scale 2))

(defun trim-screen (rows)
  "ROWS without the empty rows at the end."
  (let ((last (position "" rows :test #'string/= :from-end t)))
    (subseq rows 0 (if last (1+ last) 0))))

(defun stage-tui ()
  "-> (values equal-states states)."
  (let* ((backend (uit:make-ui-tui-backend :cols 76 :rows 22 :clock :virtual))
         (run (apply #'ui:make-ui-run (make-desk) backend :name "desk-tui" :agent-access :act
                     (desk-run-options)))
         (labels '()) (screens '()))
    (ui:ui-run-start run)
    (ui:ui-run-step run)
    (unwind-protect
         (multiple-value-bind (equal-states states)
             (play-session run :facts (backend-facts :tui)
                               :frame (lambda (index label)
                                        (declare (ignore index))
                                        (push label labels)
                                        (push (uit:ui-tui-screen run) screens)))
           (setf labels (nreverse labels) screens (nreverse screens))
           (write-text-file (recording-file "tui.txt")
                            (frames-text labels
                                         (mapcar (lambda (rows)
                                                   (format nil "~{~a~%~}" (trim-screen rows)))
                                                 screens)))
           (loop for label in labels
                 for rows in screens
                 for index from 0
                 when (member index *shown-steps*)
                   do (out "~%  ~d. ~a~%" index label)
                      (show-screen (trim-screen rows)))
           (out "~%  terminal, 76 x 22 cells: ~d of ~d states; recordings/tui.txt~%"
                equal-states states)
           (let ((count (render-screens "tui" screens)))
             (when count
               (frames-to-video "tui" count (recording-file "tui.mp4"))))
           (values equal-states states))
      (ui:ui-stop run))))

;;; A run with a loop of its own, on another thread ---------------------------

(defun call-with-threaded-run (name backend function &rest run-options)
  "RUN-UI of the desk on BACKEND under NAME on a new thread; FUNCTION is called
with the live run on this thread. The run is stopped on every exit."
  (let* ((failure nil)
         (output *standard-output*)
         (thread (bt:make-thread
                  (lambda ()
                    (let ((*standard-output* output))
                      (with-quiet-log ()
                        (handler-case (apply #'ui:run-ui (make-desk) :backend backend :name name
                                             (append run-options (desk-run-options)))
                          (error (c) (setf failure c))))))
                  :name name)))
    (flet ((live-run ()
             (let ((run (ui:find-ui-run name)))
               (and run (ui:ui-run-live-p run) run))))
      (unwind-protect
           (let ((run (wait-until (lambda () (or failure (live-run))) :timeout 15)))
             (when failure (error failure))
             (unless run (error "the run ~a did not start" name))
             (funcall function run))
        (let ((run (live-run)))
          (when run (ignore-errors (ui:ui-stop run))))
        (check (wait-until (lambda () (not (bt:thread-alive-p thread))))
               (format nil "the run ~a ended" name))))))

;;; 3. The webview backend's page, filmed -------------------------------------

(defvar *film-beside* nil
  "NIL, or a title: the film's page then keeps to the left 60% of the window and
a transcript with that title is put beside it (see SIDE-SCRIPT).")

(defparameter *side-page-style*
  "body{margin:0;max-width:60%}dialog,[role=dialog],[role=alertdialog]{left:30%}#side{position:fixed;z-index:20;top:0;right:0;bottom:0;width:40%;display:flex;flex-direction:column;background:var(--surface);border-left:1px solid var(--line)}#side h1{padding:12px 16px;font-size:13px;border-bottom:1px solid var(--line)}#side-log{flex:1;overflow:auto;padding:12px 16px 20px;display:flex;flex-direction:column;gap:8px}#side-log div{flex:0 0 auto;padding:7px 10px;border:1px solid var(--line);border-radius:8px;background:var(--raised);white-space:pre-wrap;overflow-wrap:anywhere}#side-log b{display:block;font-size:11px;letter-spacing:.05em;text-transform:uppercase;color:var(--muted)}#side-log .call{font-family:var(--font-mono);font-size:12px}#side-log .reply{margin-left:18px;color:var(--muted)}#side-log .person{border-color:var(--warn)}#side-log .goal,#side-log .says{border-color:var(--accent);background:var(--accent-soft)}"
  "The rules that make room for the transcript and draw it, in the theme's own
custom properties.")

(defun side-script (title)
  "The script that puts an empty transcript, titled TITLE, beside the page it
runs in, and defines say(kind, label, text), which adds a line to it. The rules
go in a constructed stylesheet and the pane is outside the element the run's
commits replace, so neither the page's policy nor a commit removes them."
  (format nil "(function(){var s=new CSSStyleSheet();s.replaceSync(~a);document.adoptedStyleSheets=[s];var a=document.createElement('aside');a.id='side';var h=document.createElement('h1');h.textContent=~a;var l=document.createElement('div');l.id='side-log';a.appendChild(h);a.appendChild(l);document.body.appendChild(a);window.say=function(kind,label,text){var d=document.createElement('div');d.className=kind;var b=document.createElement('b');b.textContent=label;d.appendChild(b);d.appendChild(document.createTextNode(text));l.appendChild(d);l.scrollTop=l.scrollHeight};return 1})()"
          (json-protocol:encode *side-page-style*) (json-protocol:encode title)))

(defun call-with-filmed-page (name function &rest run-options)
  "The desk on the webview backend in :browser mode, its page open in a headless
browser that is being filmed. FUNCTION gets the run and the browser; when it
returns the film is written to recordings/NAME.mp4. -> FUNCTION's values, or
NIL without a browser."
  (let* ((url nil)
         (backend (webview:make-webview-backend :mode :browser
                                                :open (lambda (open-url) (setf url open-url)))))
    (apply #'call-with-threaded-run name backend
           (lambda (run)
             (unless (wait-until (lambda () url))
               (error "the webview backend gave no URL to open"))
             (call-with-chrome
              (lambda (chrome)
                (progn
                  (browser:navigate chrome url)
                  (when *film-beside*
                    (browser:eval-js chrome (side-script *film-beside*))))
                (check (wait-until (lambda () (eql (webview:webview-backend-views backend) 1)))
                       "the page holds the run's commit stream")
                (let ((recording (record:start-recording chrome :audio nil)))
                  (unwind-protect
                       (multiple-value-prog1 (funcall function run chrome)
                         (sleep *frame-seconds*)
                         (record:stop-recording recording)
                         (handler-case
                             (let ((file (recording-file (format nil "~a.mp4" name))))
                               (record:write-video recording file)
                               (out "  ~a: the page filmed in headless Chrome~%"
                                    (file-namestring file)))
                           (record:ffmpeg-not-found ()
                             (out "  no ffmpeg: no film of the page~%"))))
                    (record:discard-recording recording))))
              :width (if *film-beside* 1560 1000) :height (if *film-beside* 940 1300)))
           run-options)))

(defun stage-webview ()
  "-> (values equal-states states), or NIL without a browser."
  (call-with-filmed-page
   "webview"
   (lambda (run chrome)
     (multiple-value-bind (equal-states states)
         (play-session run :facts (backend-facts :webview)
                           :frame (lambda (index label)
                                    (declare (ignore label))
                                    (sleep *frame-seconds*)
                                    (when (member index *shown-steps*)
                                      (write-octets-file (frame-file "webview" index)
                                                         (browser:screenshot chrome)))))
       (out "  webview page: ~d of ~d states~%" equal-states states)
       (values equal-states states)))
   :agent-access :act))

;;; 4. Native widgets (IUP) ---------------------------------------------------

(defun native-window-number (run key-path)
  "The window server's number of the native window of the node at KEY-PATH, or
NIL: where there is none, and on a system this demo cannot capture a window on."
  #+darwin
  (ui:ui-call
   (lambda ()
     (let* ((handle (iup:iup-native-handle run key-path))
            (window (and handle (iup-native:iup-attribute-pointer handle "WID"))))
       (and window
            (not (cffi:null-pointer-p window))
            (cffi:foreign-funcall "objc_msgSend" :pointer window
                                  :pointer (cffi:foreign-funcall "sel_registerName"
                                                                 :string "windowNumber" :pointer)
                                  :long))))
   :run run :wait t)
  #-darwin
  (progn run key-path nil))

(defun capture-native-window (run file)
  "A PNG of the desk's alert when one is up, else of its main window, taken by
the system's screencapture by window number: only that window, whatever covers
it. -> FILE, or NIL when no capture was made."
  (let ((number (or (ignore-errors (native-window-number run '("desk" "confirm")))
                    (native-window-number run '("desk")))))
    (when number
      (process:run (list "screencapture" "-x" "-o" "-l" (princ-to-string number) (namestring file))
                   :backend (process-backend-uiop:make-uiop-process-backend))
      (and (probe-file file) file))))

(defun drive-native (run)
  "Driver thread of the IUP stage. -> (equal-states states frames)."
  (let ((frames 0))
    (multiple-value-bind (equal-states states)
        (play-session run :facts (backend-facts :iup)
                          :frame (lambda (index label)
                                   (declare (ignore label))
                                   (sleep 0.4)
                                   (when (capture-native-window run (frame-file "iup" index))
                                     (incf frames))))
      (list equal-states states frames))))

(defun stage-iup (&key (timeout 90))
  "The desk in a native window. The calling thread becomes IUP's UI thread (on
macOS it must be the main thread); a second thread plays the session.
-> (values equal-states states)."
  (let* ((backend (iup:make-iup-backend :show :inactive :native-dialogs nil))
         (output *standard-output*)
         (result nil)
         (returned nil)
         (driver (bt:make-thread
                  (lambda ()
                    (let ((*standard-output* output)
                          (run (wait-until (lambda ()
                                             (or returned
                                                 (let ((run (ui:find-ui-run "desk-iup")))
                                                   (and run (ui:ui-run-live-p run) run))))
                                           :timeout 15)))
                      (when (typep run 'ui:ui-run)
                        (with-quiet-log ()
                          (unwind-protect
                               (setf result (handler-case (drive-native run)
                                              (error (c) c)))
                            (when (ui:ui-run-live-p run)
                              (ignore-errors (ui:ui-stop run))))))))
                  :name "desk-iup driver"))
         (watchdog (bt:make-thread
                    (lambda ()
                      (unless (wait-until (lambda () returned) :timeout timeout)
                        (ignore-errors (ui:backend-quit backend))))
                    :name "desk-iup watchdog")))
    (unwind-protect
         (with-quiet-log ()
           (apply #'ui:run-ui (make-desk) :backend backend :name "desk-iup" :agent-access :act
                                          :on-main-thread t (desk-run-options)))
      (setf returned t)
      (wait-until (lambda () (not (bt:thread-alive-p driver))) :timeout 10)
      (bt:join-thread watchdog))
    (when (typep result 'condition) (error result))
    (unless result (error "the native window did not open"))
    (destructuring-bind (equal-states states frames) result
      (out "  native window (IUP ~a): ~d of ~d states"
           (iup-native:iup-platform) equal-states states)
      (if (= frames states)
          (progn (out "; ~d frames by window number~%" frames)
                 (frames-to-video "iup" frames (recording-file "iup.mp4")))
          (out "; no window capture on this system~%"))
      (values equal-states states))))
