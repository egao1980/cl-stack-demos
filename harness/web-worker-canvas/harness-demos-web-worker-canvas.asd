(defsystem "harness-demos-web-worker-canvas"
  :version "0.1.0"
  :description "A chart that a Lisp image in a web worker draws on an HTML canvas: canvas-protocol draw lists through canvas-backend-html (cl-stack#1513)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-web-worker" "0.4.2")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "canvas-protocol" "0.22.0")
               (:version "canvas-backend-html" "0.2.0")
               (:version "json-protocol" "0.22.1"))
  ;; cl-repo bundle --target emscripten/wasm32: what worker.js calls by name, and the file
  ;; that puts the JavaScript halves of the loaded systems into the bundle.
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("web-worker-canvas:start" "web-worker-canvas:entry")
                                  :after-load "web/js-modules.lisp")))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "app")))
