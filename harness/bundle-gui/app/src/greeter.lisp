(defpackage #:greeter
  (:use #:cl)
  (:local-nicknames (#:ui #:stack-ui) (#:webview #:stack-ui-webview)
                    (#:webview-natives #:cl-stack-webview)
                    (#:image #:stack-image) (#:bt #:bordeaux-threads))
  (:export #:main))
(in-package #:greeter)

;;; The program: a name field, a button and the greeting.

(defclass greeter () ())

(defmethod ui:ui-init ((program greeter))
  (list :name "" :greeting ""))

(defmethod ui:ui-update ((program greeter) model message)
  (destructuring-bind (kind &optional value) (if (consp message) message (list message))
    (ecase kind
      (:name (list :name value :greeting (getf model :greeting)))
      (:greet (list :name (getf model :name)
                    :greeting (format nil "Hello, ~a." (getf model :name)))))))

(defmethod ui:ui-view ((program greeter) model)
  (ui:window
   (list (ui:text "This window belongs to greeter.exe, started with no console." :key "what")
         (ui:text-input "name" :key "name" :label "Name"
                               :value (getf model :name) :on-change :name)
         (ui:button "Greet" :key "greet" :on-click :greet
                            :enabled (string/= "" (getf model :name)))
         (ui:text (getf model :greeting) :key "greeting"))
   :key "greeter" :title "Greeter"))

;;; The film: another thread uses the greeter and writes the window's picture
;;; after each step.

(defun live-run ()
  (loop repeat 1500
        for run = (ui:find-ui-run "greeter")
        when (and run (ui:ui-run-live-p run)) return run
        do (sleep 0.02)))

(defun film (run directory)
  (let ((number 0))
    (flet ((shoot ()
             (sleep 0.5)
             (let ((file (merge-pathnames (format nil "frame-~d.png" (incf number)) directory)))
               (with-open-file (out file :direction :output :if-exists :supersede
                                         :element-type '(unsigned-byte 8))
                 (write-sequence (image:encode-image (ui:ui-capture '("greeter") :run run) :png)
                                 out)))))
      (shoot)
      (loop for name in '("A" "Ad" "Ada")
            do (ui:ui-act '("greeter" "name") :change :value name :run run)
               (shoot))
      (ui:ui-act '("greeter" "greet") :click :run run)
      (shoot)
      (format t "~d pictures taken~%" number))))

(defun main ()
  "The greeter in a window of this process. With the argument --helper the
window belongs to cl-stack-webview's helper program. With --film DIRECTORY the
greeter uses itself, writes pictures there and closes."
  (let* ((arguments (uiop:command-line-arguments))
         (helper (member "--helper" arguments :test #'equal))
         (film (second (member "--film" arguments :test #'equal)))
         (filming (and film
                       (bt:make-thread
                        (lambda ()
                          (let ((run (live-run)))
                            (when run
                              (unwind-protect
                                   (film run (uiop:parse-native-namestring film :ensure-directory t))
                                (ui:ui-stop run)))))
                        :name "film"))))
    (format t "greeter starts~%")
    ;; `cl-repo bundle` leaves the directory of the bundled libraries and helper
    ;; programs here. cl-stack-webview still looks for its helper where it was
    ;; when the program was built, until it is told (cl-stack-webview#10).
    (when uiop:*image-dumped-p*
      (webview-natives:load-natives :directory (first cffi:*foreign-library-directories*)))
    (when helper
      (format t "helper program: ~:[none~;~:*~a~]~%"
              (ignore-errors (uiop:native-namestring (webview-natives:helper-executable)))))
    ;; No helper program: say why, and show the window in this process instead.
    (handler-bind ((webview:webview-mode-unavailable
                     (lambda (condition)
                       (format t "~a (~s)~%going on with :in-process~%"
                               (type-of condition) (webview:webview-error-reason condition))
                       (invoke-restart (find-restart 'use-value condition) :in-process))))
      (ui:run-ui (make-instance 'greeter)
                 :backend (webview:make-webview-backend :mode (if helper :helper :in-process))
                 :name "greeter" :agent-access :act))
    (when filming (bt:join-thread filming))
    (format t "greeter ends~%")
    t))
