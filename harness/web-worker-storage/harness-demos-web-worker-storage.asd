(defsystem "harness-demos-web-worker-storage"
  :version "0.3.0"
  :description "Demo of web-worker-storage 0.1.1 and cl-stack-web-worker 0.5.1 (cl-stack#1480): a notes application whose Lisp image runs in a web worker and keeps the notes in a file that is still there after a reload"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-web-worker" "0.5.1")
               (:version "web-worker-storage" "0.1.1")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "cl-stack-pathlib" "0.30.1"))
  ;; cl-repo bundle --target emscripten/wasm32: what worker.js calls by name, and the file
  ;; that puts the JavaScript halves of the loaded systems into the bundle.
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("web-worker-notes:start" "web-worker-notes:entry")
                                  :after-load "web/js-modules.lisp")))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "notes")))
