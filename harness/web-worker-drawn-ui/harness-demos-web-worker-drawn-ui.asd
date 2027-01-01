(defsystem "harness-demos-web-worker-drawn-ui"
  :version "0.1.0"
  :description "The programs of ui-protocol's gallery with their widgets drawn by Lisp, in a browser: ui-backend-rendered-html on a canvas of the page (cl-stack#1514)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-web-worker" "0.5.0")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "concurrency-protocol" "0.5.0")
               (:version "ui-protocol" "0.29.0")
               "ui-protocol/gallery"
               (:version "ui-layout" "0.7.2")
               (:version "ui-backend-rendered" "0.1.3")
               (:version "ui-backend-rendered-html" "0.1.0")
               (:version "json-protocol" "0.22.1"))
  ;; cl-repo bundle --target emscripten/wasm32: what worker.js calls by name, and the file
  ;; that puts the JavaScript halves of the loaded systems into the bundle.
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("web-worker-drawn-ui:start"
                                                   "web-worker-drawn-ui:entry")
                                  :after-load "web/js-modules.lisp")))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "app")))
