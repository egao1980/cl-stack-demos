;;;; world.lisp -- The world the browser gets: the application and what it depends on,
;;;; loaded through ASDF on the wasm VM. build-site.sh loads this file and saves the world.

(in-package #:cl-user)

;; build-site.sh gives the paths: the VM under Node.js does not see the environment.
(defvar *systems*)                      ; the Lisp sources
(defvar *app*)                          ; this demo
(defvar *fasls*)                        ; where compiled files go: the sources are read-only
(defvar *js-files*)                     ; the file that gets the list below

(asdf:initialize-source-registry
 (list :source-registry (list :tree *systems*) (list :directory *app*)
       :ignore-inherited-configuration))
(asdf:initialize-output-translations
 (list :output-translations (list t *fasls*) :ignore-inherited-configuration))
(asdf:load-system "harness-demos-web-worker-canvas")

;;; The JavaScript halves of the loaded systems, in load order: the bridge first.
(with-open-file (out *js-files* :direction :output :if-exists :supersede)
  (dolist (module (stable-sort (js-bridge-protocol:js-modules)
                               (lambda (a b)
                                 (and (string= a "js-bridge") (string/= b "js-bridge")))
                               :key #'js-bridge-protocol:js-module-name))
    (format out "~a~%" (namestring (js-bridge-protocol:js-module-pathname module)))))

(dolist (name '("cl-stack-web-worker" "js-bridge-backend-miser" "js-bridge-protocol"
                "canvas-protocol" "canvas-backend-html" "theme-protocol"))
  (format t "~&~a ~a~%" name (asdf:component-version (asdf:find-system name))))
