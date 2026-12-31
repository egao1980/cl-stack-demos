;;;; load-libs.lisp -- load ui-protocol, its headless run and ui-wire into the world,
;;;; through ASDF, on the WebAssembly VM (under Node), so read-time features are the
;;;; target's. /deps/systems holds the cl-repo source closure.

(in-package #:cl-user)

(push #p"/build/miser/build/modules/" miser-ext:*module-directories*)

(asdf:initialize-source-registry
 '(:source-registry (:tree #p"/deps/systems/") :ignore-inherited-configuration))

;; The mounts are read-only: compiled files go to the build volume.
(asdf:initialize-output-translations
 '(:output-translations (t #p"/build/wasm-fasl/**/*.*") :ignore-inherited-configuration))

(dolist (system '("ui-protocol" "ui-protocol/headless" "ui-wire"))
  (let ((start (get-internal-real-time)))
    (asdf:load-system system)
    (format t "~&loaded ~A ~A in ~,1F s~%" system
            (asdf:component-version (asdf:find-system system))
            (/ (- (get-internal-real-time) start) (float internal-time-units-per-second)))
    (finish-output)))
