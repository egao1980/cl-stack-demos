;;;; The departures board (../web-worker-pwa/), built once, described once, and packaged as
;;;; two builds of an installable web application. web/check.js then uses them in a browser.

(in-package #:harness-demos-pwa-packaging)

(defun here (relative)
  (asdf:system-relative-pathname "harness-demos-pwa-packaging" relative))

(defun say (control &rest arguments)
  (format t "~&  ~?~%" control arguments))

(defun section (title)
  (format t "~2&~A~%" title))

;;; 1. The world

(defun build-world ()
  "The directory with the world of the board, built with cl-repo bundle. The world keeps the
name of its work directory, so that is not one below the home directory."
  (bundle-application
   "harness-demos-web-worker-pwa"
   :directory (here "../web-worker-pwa/") :output (here "work/world/")
   :target "emscripten/wasm32"
   :work (merge-pathnames "pwa-packaging-build/" (uiop:temporary-directory))
   :miser (uiop:ensure-directory-pathname (uiop:getenv "MISER_DIR"))))

;;; 2. The description

(defun describe-board (world &key (version "1.0.0") (board "web/boards/first.json")
                               (icons (make-icon-set
                                       :sources (list (here "../web-worker-pwa/web/icon-512.png"))))
                               payloads)
  (make-application
   :name "departures" :version version :display-name "Departures"
   :summary "A departures board that starts with no network"
   :payloads (append
              (list (make-payload :source world :role :program)
                    (make-payload :source (here "web/page.js") :destination "page.js")
                    (make-payload :source (here "web/style.css") :destination "style.css")
                    (make-payload :source (here "web/wire.js") :destination "wire.js")
                    (make-payload :source (here "../web-worker-pwa/app.toml")
                                  :destination "app.toml" :role :configuration)
                    (make-payload :source (here board) :destination "departures.json"
                                  :role :data))
              payloads)
   :entry-points (list (make-entry-point :name "departures" :executable "app.mir" :kind :gui))
   :desktop-entry (make-desktop-entry :categories '("Travel") :autostart t)
   :icons icons))

(defun backend (&rest options)
  (apply #'make-pwa-backend
         (append options
                 '(:theme-color "#1f3a5f" :styles ("style.css") :worker-scripts ("wire.js")
                   :scripts ("js/wire-view.js" "js/dom-view.js" "page.js")))))

;;; 3. Packages

(defun package-board (application backend)
  "Package APPLICATION below work/packages/, saying what the web cannot do and, when the
package is there already, that it is replaced."
  (handler-bind
      ((unsupported-feature (lambda (condition)
                              (say "left out: ~(~A~): ~A"
                                   (unsupported-feature-name condition)
                                   (unsupported-feature-reason condition))
                              (muffle-warning condition)))
       (package-exists (lambda (condition)
                         (say "package-exists, and its CONTINUE restart: replace it")
                         (continue condition))))
    (build-package application backend :output-directory (here "work/packages/"))))

(defun show-package (result)
  (let ((files (loop with package = (package-result-path result)
                     for path in (package-result-paths result)
                     for file = (uiop:file-exists-p (merge-pathnames path package))
                     when file
                       collect (cons path (with-open-file (in file :element-type '(unsigned-byte 8))
                                            (file-length in))))))
    (say "~D files, ~:D bytes" (length files) (reduce #'+ files :key #'cdr))
    (loop for (path . size) in files
          do (say "  ~12:D  ~A" size path))))

;;; 4. When the description is wrong

(defun refused-p (kinds application backend)
  "True when APPLICATION is refused with problems of exactly KINDS."
  (handler-case (handler-bind ((unsupported-feature #'muffle-warning))
                  (build-package application backend
                                 :output-directory (here "work/refused/"))
                  nil)
    (invalid-application (condition)
      (let ((problems (invalid-application-problems condition)))
        (dolist (problem problems)
          (say "~(~A~): ~A" (problem-kind problem) (problem-message problem)))
        (and (equal kinds (mapcar #'problem-kind problems))
             (not (uiop:directory-exists-p (here "work/refused/departures-1.0.0-pwa/"))))))))

(defun run-demos ()
  "Run every step. True when each did what it should."
  (section "1. cl-repo bundle: the world for the browser")
  (let ((world (build-world))
        (next (make-payload :source (format nil ".ui-title { background: #14532d }~%")
                            :destination "next.css")))
    (section "2. The package")
    (show-package (package-board (describe-board world) (backend)))
    (section "3. The next build: another style, another board")
    (let ((application (describe-board world :version "1.1.0" :board "web/boards/second.json"
                                             :payloads (list next)))
          (backend (backend :styles '("style.css" "next.css"))))
      (package-board application backend)
      (say "and again:")
      (package-board application backend))
    (section "4. What is refused, with nothing written")
    (let ((ok (and (refused-p '(:missing-icons) (describe-board world :icons nil) (backend))
                   (refused-p '(:function-not-kept) (describe-board world)
                              (backend :entry-function "web-worker-board:turn"))
                   (refused-p '(:page-file) (describe-board world)
                              (backend :scripts '("data/departures.json")))
                   t)))
      (format t "~2&~:[Something did not go as expected.~;Every step did what it should.~]~%" ok)
      ok)))
