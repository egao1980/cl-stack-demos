;;;; ui-backend-webview 0.1.0 (slice U1): the ui-protocol gallery in real windows.
;;;;
;;;; A run lives on its own thread. The demo is the agent: it reads the tree and
;;;; acts by key path from the calling thread. A headless run of the same program
;;;; takes the same steps, and the two agent trees are compared after each one.

(in-package #:harness-demos-ui-webview)

(defparameter *timeout* 20
  "Seconds a window may take to open, to close or to reach an expected state.")

(defvar *run-counter* 0)
(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun check (ok label)
  "Count one self-check; print it only when it fails. Returns OK."
  (incf *checks*)
  (unless ok
    (incf *mismatches*)
    (out "  MISMATCH: ~a~%" label))
  ok)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (out "~%== ~a ==~%" ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))))

(defun wait-until (predicate &key (timeout *timeout*))
  "Poll PREDICATE. -> its value, or NIL after TIMEOUT seconds."
  (loop with end = (+ (get-internal-real-time)
                      (* timeout internal-time-units-per-second))
        for value = (funcall predicate)
        when value return value
        when (> (get-internal-real-time) end) return nil
        do (sleep 0.02)))

;;; A run on its own thread, always stopped ----------------------------------

(defun call-with-run (program backend function &key on-unavailable)
  "Run PROGRAM on BACKEND on a new thread and call FUNCTION with the run. The
run is stopped (window closed, server down) on every exit. ON-UNAVAILABLE gets
a WEBVIEW-MODE-UNAVAILABLE and the restarts the backend offers for it."
  (let* ((name (format nil "demo-~d" (incf *run-counter*)))
         (failure nil)
         (thread
           (bt:make-thread
            (lambda ()
              (let ((outer (compute-restarts)))
                (handler-case
                    (handler-bind
                        ((webview:webview-mode-unavailable
                           (lambda (c)
                             (when on-unavailable
                               (funcall on-unavailable c
                                        (remove-if (lambda (restart) (member restart outer))
                                                   (compute-restarts c)))))))
                      (ui:run-ui program :backend backend :name name :agent-access :act))
                  (error (c) (setf failure c)))))
            :name name)))
    (unwind-protect
         (progn
           (unless (wait-until (lambda ()
                                 (or failure
                                     (and (ui:find-ui-run name)
                                          (webview:webview-backend-url backend)))))
             (error "the run ~a did not start in ~d s" name *timeout*))
           (when failure (error failure))
           (multiple-value-prog1 (funcall function (ui:find-ui-run name))
             (when failure (error failure))))
      (let ((run (ui:find-ui-run name)))
        (when (and run (ui:ui-run-live-p run))
          (ui:ui-stop run)))
      (check (wait-until (lambda () (not (bt:thread-alive-p thread))))
             (format nil "the run ~a ended" name))
      (check (null (webview:webview-backend-url backend))
             (format nil "the server of ~a is down" name)))))

(defmacro with-run ((run program backend &rest keys) &body body)
  `(call-with-run ,program ,backend (lambda (,run) ,@body) ,@keys))

(defun wait-for-window (backend)
  "Wait until the window has loaded the page and holds its commit stream."
  (check (wait-until (lambda () (eql (webview:webview-backend-views backend) 1)))
         "the window shows the page"))

;;; Steps of a gallery agent script ------------------------------------------

(defun act (run key-path action &rest value)
  "UI-ACT, taking SKIP-ACTION when refused. -> :DONE, or :REFUSED and the reason."
  (let ((reason nil))
    (handler-bind ((ui:ui-not-actionable
                     (lambda (c)
                       (setf reason (ui:ui-error-reason c))
                       (invoke-restart (find-restart 'ui:skip-action c)))))
      (if value
          (ui:ui-act key-path action :value (first value) :run run)
          (ui:ui-act key-path action :run run)))
    (if reason (values :refused reason) :done)))

(defun tree-text (run)
  (ui:ui-tree-text (ui:ui-tree :run run)))

(defun same-tree-p (run reference)
  (string= (tree-text run) (tree-text reference)))

(defun advance (run reference seconds)
  "Move the virtual clock of REFERENCE on; the window's clock is a real one. A
run whose timers are stopped must still show the same tree after SECONDS."
  (headless:ui-advance reference seconds)
  (if (same-tree-p run reference)
      (sleep seconds)
      (wait-until (lambda () (same-tree-p run reference)))))

(defun take-step (run reference step)
  "Take STEP on the window's RUN and on the headless REFERENCE. -> as ACT."
  (ecase (first step)
    (:act
     (apply #'act reference (rest step))
     (apply #'act run (rest step)))
    ;; what a platform reports and an agent cannot do: resize, focus, drop, theme
    (:fire
     (apply #'headless:ui-fire reference (rest step))
     (headless:ui-step reference)
     (apply #'webview:webview-inject run (rest step))
     :done)
    (:advance
     (advance run reference (second step))
     :done)))

(defun drive (name mode &key then)
  "Show the gallery program NAME in a MODE window and take its agent script.
-> steps done, steps refused, steps in the script. THEN is called with the run
before the window closes."
  (let ((script (gallery:gallery-agent-script name))
        (backend (webview:make-webview-backend :mode mode))
        (reference (headless:make-headless-ui (gallery:gallery-program name)
                                              :agent-access :act))
        (done 0) (refused 0))
    (out "~%~(~a~) (~(~s~) window)~%" name mode)
    (unwind-protect
         (with-run (run (gallery:gallery-program name) backend)
           (wait-for-window backend)
           (dolist (step script)
             (multiple-value-bind (outcome reason) (take-step run reference step)
               (ecase outcome
                 (:done (incf done))
                 (:refused
                  (incf refused)
                  (out "  refused (~(~a~)): ~s~%" reason (rest step))))
               (check (same-tree-p run reference)
                      (format nil "~(~a~): the headless tree after ~s" name step))))
           (out "  ~d of ~d steps done, ~d refused~%  final tree:~%~{    ~a~%~}"
                done (length script) refused
                (uiop:split-string (string-right-trim '(#\Newline) (tree-text run))
                                   :separator '(#\Newline)))
           (when then (funcall then run)))
      (ui:ui-stop reference))
    (values done refused (length script))))

;;; 1. The gallery -----------------------------------------------------------

(defun demo-gallery ()
  "-> steps done, refused and in total, over every window."
  (let ((done 0) (refused 0) (total 0) (windows 0))
    (loop for (name mode) in (append (mapcar (lambda (name) (list name :helper))
                                             (gallery:gallery-names))
                                     '((:form :in-process)))
          do (multiple-value-bind (d r n) (drive name mode)
               (incf windows)
               (incf done d)
               (incf refused r)
               (incf total n)))
    (out "~%~d windows: ~d of ~d steps done, ~d refused~%" windows done total refused)))

;;; 2. A screenshot ----------------------------------------------------------

(defun write-octets (octets file)
  (with-open-file (stream file :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
    (write-sequence octets stream))
  (length octets))

(defun demo-screenshot (file)
  (drive :form :helper
         :then (lambda (run)
                 (let* ((image (ui:ui-capture '("main") :run run))
                        (size (write-octets (image:encode-image image :png) file)))
                   (check (and (> (image:image-width image) 100)
                               (> (image:image-height image) 100))
                          "the screenshot has a size")
                   (out "  (ui-capture '(\"main\")) => ~d x ~d pixels; ~a, ~:d bytes~%"
                        (image:image-width image) (image:image-height image)
                        (file-namestring file) size)))))

;;; 3. No WebView2 runtime ---------------------------------------------------

(defun call-with-empty-directory (function)
  (let ((directory (uiop:ensure-directory-pathname
                    (merge-pathnames (format nil "ui-webview-demo-no-runtime-~36r/"
                                             (random (expt 36 8) (make-random-state t)))
                                     (uiop:temporary-directory)))))
    (ensure-directories-exist directory)
    (unwind-protect (funcall function directory)
      (uiop:delete-empty-directory directory))))

(defun demo-missing-runtime (mode)
  (call-with-empty-directory
   (lambda (directory)
     (let ((backend (webview:make-webview-backend :mode mode :open nil
                                                  :runtime-directory directory))
           (seen nil))
       (with-run (run (gallery:gallery-program :counter) backend
                      :on-unavailable
                      (lambda (c restarts)
                        (setf seen (list :report (uiop:frob-substrings (princ-to-string c)
                                                                       (list (namestring directory))
                                                                       "<the empty directory>")
                                         :mode (webview:webview-error-mode c)
                                         :reason (webview:webview-error-reason c)
                                         :cause (type-of (webview:webview-error-cause c))
                                         :restarts (mapcar #'restart-name restarts)))
                        (invoke-restart (find-restart 'webview:use-browser c))))
         (out "~%:mode ~(~s~), :runtime-directory an empty directory~%" mode)
         (check (eq (getf seen :reason) :runtime-missing) "reason :runtime-missing")
         (out "  webview-mode-unavailable: ~a~%" (getf seen :report))
         (out "  mode ~s, reason ~s~%  cause ~s~%  restarts offered: ~s~%"
              (getf seen :mode) (getf seen :reason) (getf seen :cause) (getf seen :restarts))
         (check (eq (webview:webview-backend-mode backend) :browser) "the run is in :browser")
         (out "  after USE-BROWSER (:open nil, so no browser starts): mode ~s, ~d page~:p open~%"
              (webview:webview-backend-mode backend) (webview:webview-backend-views backend))
         (check (eq (act run '("main" "inc") :click) :done) "the run takes a click")
         (out "  the run goes on: after a click on \"+\", ~a~%"
              (string-right-trim '(#\Newline)
                                 (ui:ui-tree-text (ui:ui-tree :run run :root '("main" "count"))))))
       (out "  stopped: url ~s~%" (webview:webview-backend-url backend))))))

;;; Entry point --------------------------------------------------------------

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun run-demo (&key (screenshot (asdf:system-relative-pathname
                                   "harness-demos-ui-webview" "screenshot.png")))
  "Run every section; SCREENSHOT is the PNG file to write. -> true when no
section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-backend-webview ~a, cl-stack-webview ~a, ui-protocol ~a~%~a ~a~%(~a ~a)~%"
       (system-version "ui-backend-webview") (system-version "cl-stack-webview")
       (system-version "ui-protocol")
       (native:runtime-name) (native:runtime-version)
       (lisp-implementation-type) (lisp-implementation-version))
  (let ((log:*log-level* :warn)) ; UI-ACT logs every action at :INFO
    (section "1. The gallery in real windows, driven by its agent scripts"
      (demo-gallery))
    (section "2. A screenshot of the window"
      (demo-screenshot screenshot))
    (section "3. No WebView2 runtime: WEBVIEW-MODE-UNAVAILABLE and USE-BROWSER"
      (demo-missing-runtime :helper)
      (demo-missing-runtime :in-process)))
  (out "~%== Summary ==~%~d checks, ~d mismatches, sections stopped: ~s~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
