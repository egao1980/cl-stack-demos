;;;; js-files.lisp -- The page's half of ui-wire goes from its package into the bundle.
;;;; `cl-repo bundle --target` runs this file before it saves the world (:after-load in the
;;;; .asd) and defines *BUNDLE-DIRECTORY*.

(in-package :cl-user)

(dolist (name '("wire-view.js" "dom-view.js"))
  (uiop:copy-file (asdf:system-relative-pathname "ui-wire" (concatenate 'string "js/" name))
                  (concatenate 'string *bundle-directory* name)))
(dolist (name '("ui-protocol" "ui-wire"))
  (format t "~&~a ~a~%" name (asdf:component-version (asdf:find-system name))))
