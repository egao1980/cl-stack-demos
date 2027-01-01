;;;; js-modules.lisp -- After the application is loaded on the WebAssembly VM and before its
;;;; world is saved: the JavaScript halves of the loaded systems go into the bundle, as js/,
;;;; with js/modules.js, which loads them in load order, the bridge first.
;;;; `cl-repo bundle --target` runs this file (:after-load in the .asd) and defines
;;;; *BUNDLE-DIRECTORY*. ../pwa-packaging builds this application that way.

(in-package #:cl-user)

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

;; The page's half of ui-wire is not a module of the worker: the page loads it.
(dolist (name '("wire-view.js" "dom-view.js"))
  (uiop:copy-file (asdf:system-relative-pathname "ui-wire" (concatenate 'string "js/" name))
                  (concatenate 'string *bundle-directory* "js/" name)))
