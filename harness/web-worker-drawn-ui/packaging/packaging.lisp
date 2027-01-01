(defpackage #:harness-demos-web-worker-drawn-ui-packaging
  (:use #:cl #:app-package-protocol #:app-package-backend-pwa)
  (:export #:package-drawn-ui))
(in-package #:harness-demos-web-worker-drawn-ui-packaging)

(defun here (relative)
  (asdf:system-relative-pathname "harness-demos-web-worker-drawn-ui-packaging"
                                 (concatenate 'string "../" relative)))

(defun describe-drawn-ui (bundle)
  "The application. BUNDLE is the directory that cl-repo bundle wrote."
  (flet ((own (name)
           (make-payload :source (here (concatenate 'string "web/app/" name)) :destination name)))
    (make-application
     :name "drawn-ui" :version "0.1.0" :display-name "Widgets drawn by Lisp"
     :summary "Buttons, text fields and lists that Common Lisp draws on one canvas, in your browser"
     :payloads (list* (make-payload :source bundle :role :program)
                      (make-payload :source (here "app.toml") :destination "app.toml"
                                    :role :configuration)
                      (mapcar #'own '("index.html" "style.css" "page.js" "worker-ui.js")))
     :entry-points (list (make-entry-point :name "drawn-ui" :executable "app.mir" :kind :gui))
     :icons (make-icon-set :sources (list (here "web/app/icon-512.png"))))))

(defun package-drawn-ui (bundle output)
  "Write drawn-ui-0.1.0-pwa/ below the directory OUTPUT, from the directory BUNDLE."
  (package-result-path
   (handler-bind ((package-exists #'continue)) ; the one of the last run
     (build-package (describe-drawn-ui (uiop:ensure-directory-pathname bundle))
                    (make-pwa-backend :short-name "Drawn by Lisp" :theme-color "#1f3a5f"
                                      :background-color "#1f3a5f"
                                      :worker-scripts '("worker-ui.js"))
                    :output-directory (uiop:ensure-directory-pathname output)))))
