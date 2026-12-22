(defpackage #:harness-demos-canvas-wasm
  (:use #:cl)
  (:nicknames #:live-chart)
  (:export #:start #:stop #:publish #:current-module))
(in-package #:harness-demos-canvas-wasm)

(defun publish (expression)
  (declare (ignore expression))
  (error "Missing live transform publication"))

(defun current-module ()
  (error "Missing chart snapshot"))
