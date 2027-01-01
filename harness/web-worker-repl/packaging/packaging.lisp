(defpackage #:harness-demos-web-worker-repl-packaging
  (:use #:cl #:app-package-protocol #:app-package-backend-pwa)
  (:export #:package-repl))
(in-package #:harness-demos-web-worker-repl-packaging)

(defun here (relative)
  (asdf:system-relative-pathname "harness-demos-web-worker-repl-packaging"
                                 (concatenate 'string "../" relative)))

(defun build-world ()
  "The world remembers the name of its work directory, so that is not one below the home
directory (cl-repository#667)."
  (bundle-application
   "harness-demos-web-worker-repl"
   :directory (here "") :output (here "work/world/")
   :target "emscripten/wasm32"
   :work (merge-pathnames "web-worker-repl-build/" (uiop:temporary-directory))
   :miser (uiop:ensure-directory-pathname (uiop:getenv "MISER_DIR"))))

(defun describe-repl (world)
  (flet ((web (name) (make-payload :source (here (concatenate 'string "web/" name))
                                   :destination name)))
    (make-application
     :name "lisp-repl" :version "0.1.0" :display-name "Common Lisp REPL"
     :summary "A Common Lisp image in your browser: evaluate forms, and choose a restart when one fails"
     :payloads (list (make-payload :source world :role :program) (web "page.js") (web "style.css"))
     :entry-points (list (make-entry-point :name "lisp-repl" :executable "app.mir" :kind :gui))
     :icons (make-icon-set :sources (list (here "web/icon-512.png"))))))

(defun package-repl ()
  "Build the world, write work/packages/lisp-repl-0.1.0-pwa/ and list its files."
  (let ((result (handler-bind ((package-exists #'continue)) ; the one of the last run
                  (build-package
                   (describe-repl (build-world))
                   (make-pwa-backend
                    :short-name "Lisp REPL" :theme-color "#1f3a5f" :styles '("style.css")
                    :scripts '("js/wire-view.js" "js/dom-view.js" "page.js"))
                   :output-directory (here "work/packages/")))))
    (format t "~&~a~%" (enough-namestring (package-result-path result) (here "")))))
