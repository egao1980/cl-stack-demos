;;;; immutable.lisp -- Before the world of the suites is saved (:after-load in the .asd):
;;;; the browser has no files, so ASDF must not look for the loaded systems again.

(in-package :cl-user)

(mapc #'asdf:register-immutable-system (asdf:already-loaded-systems))
