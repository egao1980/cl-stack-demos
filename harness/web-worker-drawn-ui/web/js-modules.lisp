;;;; js-modules.lisp -- After the application is loaded on the WebAssembly VM and before its
;;;; world is saved: the JavaScript halves of the loaded systems go into the bundle, as js/,
;;;; with js/modules.js, which loads them in load order, the bridge first.
;;;; `cl-repo bundle --target` runs this file (:after-load in the .asd) and defines
;;;; *BUNDLE-DIRECTORY*.

(in-package :cl-user)

(let ((modules (stable-sort (js-bridge-protocol:js-modules)
                            (lambda (a b)
                              (and (string= a "js-bridge") (string/= b "js-bridge")))
                            :key #'js-bridge-protocol:js-module-name))
      (js (concatenate 'string *bundle-directory* "js/"))
      (names '()))
  (ensure-directories-exist js)
  (dolist (module modules)
    (let ((file (js-bridge-protocol:js-module-pathname module)))
      (uiop:copy-file file (concatenate 'string js (file-namestring file)))
      (push (format nil "'js/~a'" (file-namestring file)) names)))
  (with-open-file (out (concatenate 'string js "modules.js")
                       :direction :output :if-exists :supersede)
    (format out "importScripts(~{~a~^,~});~%" (reverse names))))

(dolist (name '("cl-stack-web-worker" "js-bridge-backend-miser" "concurrency-protocol"
                "ui-protocol" "ui-layout" "ui-backend-rendered" "ui-backend-rendered-html"
                "canvas-backend-html"))
  (format t "~&~a ~a~%" name (asdf:component-version (asdf:find-system name))))
