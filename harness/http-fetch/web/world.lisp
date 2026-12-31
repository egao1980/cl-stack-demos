;;;; world.lisp -- The world the browser gets: the application of src/app.lisp.
;;;; build-site.sh loads this on Miser's WebAssembly VM and gives the paths *systems*,
;;;; *app*, *fasls* and *js-files*.

(in-package #:cl-user)

(defvar *systems*)
(defvar *app*)
(defvar *fasls*)
(defvar *js-files*)

(asdf:initialize-source-registry
 (list :source-registry (list :tree *systems*) (list :directory *app*)
       :ignore-inherited-configuration))
(asdf:initialize-output-translations
 (list :output-translations (list t *fasls*) :ignore-inherited-configuration))
(asdf:load-system "harness-demos-http-fetch/app")

;;; The JavaScript halves of the loaded systems, js-bridge first.
(with-open-file (out *js-files* :direction :output :if-exists :supersede)
  (dolist (module (stable-sort (js-bridge-protocol:js-modules)
                               (lambda (a b)
                                 (and (string= a "js-bridge") (string/= b "js-bridge")))
                               :key #'js-bridge-protocol:js-module-name))
    (format out "~a~%" (namestring (js-bridge-protocol:js-module-pathname module)))))

(dolist (name '("http-backend-fetch" "http-protocol" "cl-stack-web-worker"))
  (format t "~&~a ~a~%" name (asdf:component-version (asdf:find-system name))))
