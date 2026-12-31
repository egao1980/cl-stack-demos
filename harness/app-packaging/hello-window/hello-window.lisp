(defpackage #:hello-window
  (:use #:cl)
  (:local-nicknames (#:ui #:ui-protocol))
  (:export #:main))
(in-package #:hello-window)

;;; `hello-window': a window with a picture, a text and a button. The picture is a
;;; resource file of the package. `--close-after N' closes the window after N seconds.

(defclass hello ()
  ((seconds :initarg :seconds :reader hello-seconds
            :documentation "Seconds until the window closes, or NIL: when the user closes it.")
   (picture :initarg :picture :reader hello-picture
            :documentation "The name of the picture as an asset of the page, or NIL.")))

(defmethod ui:ui-init ((program hello))
  (list :pressed 0 :seconds (hello-seconds program)))

(defmethod ui:ui-update ((program hello) model message)
  (destructuring-bind (&key pressed seconds) model
    ;; a tick arrives as (:tick TIME)
    (ecase (if (consp message) (first message) message)
      (:press (list :pressed (1+ pressed) :seconds seconds))
      (:tick (let ((left (1- seconds)))
               (values (list :pressed pressed :seconds left)
                       (unless (plusp left) :quit)))))))

(defmethod ui:ui-subscriptions ((program hello) model)
  (when (getf model :seconds)
    (list (ui:every 1 :tick))))

(defmethod ui:ui-view ((program hello) model)
  (destructuring-bind (&key pressed seconds) model
    (ui:window
     (append
      (when (hello-picture program)
        (list (ui:image (hello-picture program) :key "picture" :width 96 :height 96
                                                :alt "The picture of the package")))
      (list (ui:text (if (app-package-runtime:installed-p)
                         (format nil "Installed from a ~(~a~) package."
                                 (getf (app-package-runtime:layout) :format))
                         "Not installed: no layout file beside the program.")
                     :key "package")
            (ui:button "Say hello" :key "press" :on-click :press)
            (ui:text (if (zerop pressed)
                         "Nobody has pressed the button yet."
                         (format nil "Hello! Pressed ~d time~:p." pressed))
                     :key "pressed"))
      (when seconds
        (list (ui:text (format nil "This window closes in ~d s." seconds) :key "seconds"))))
     :key "main" :title "Hello from a package" :width 480 :height 360)))

(defun register-picture ()
  "Give the page the picture of the package. Its asset name, or NIL when not installed."
  (let ((path (app-package-runtime:resource-path "www/picture.png")))
    (when path
      (canvas-protocol:register-asset "hello-window/picture.png"
                                      :octets (stack-pathlib:read-bytes path)
                                      :content-type "image/png"))))

(defun show-window (options arguments)
  (declare (ignore arguments))
  ;; :IN-PROCESS: the window belongs to this process. The helper program is in the package
  ;; too, but cl-stack-webview would start the build machine's (cl-stack-webview#10).
  (ui:run-ui (make-instance 'hello :seconds (stack-cli:get-option options :close-after)
                                   :picture (register-picture))
             :backend (ui-backend-webview:make-webview-backend :mode :in-process)
             :name "hello-window"))

(defun make-app ()
  (stack-cli:make-command
   :name "hello-window" :description "Show a window" :version "1.0.0"
   :options (list (stack-cli:make-option :name "close-after" :long "close-after"
                                         :kind :integer :key :close-after
                                         :help "Close the window after so many seconds"))
   :handler #'show-window))

(defun main ()
  (cl-stack-cli:main (make-app)))
