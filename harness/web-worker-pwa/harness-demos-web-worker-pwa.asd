(defsystem "harness-demos-web-worker-pwa"
  :version "0.2.0"
  :description "A departures board as an installable web application whose Lisp image runs in a web worker: it fetches a document, keeps it in a file, shows it after a reload and starts with the server stopped (cl-stack#1510)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-web-worker" "0.4.2")
               (:version "http-backend-fetch" "0.3.0")
               (:version "web-worker-storage" "0.1.1")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "cl-stack-pathlib" "0.30.1")
               (:version "ui-protocol" "0.29.1")
               "ui-protocol/headless"
               (:version "ui-wire" "0.16.0")
               ;; For the browser's world: the facade and cl-stack-unicode depend on these on
               ;; Miser only, and cl-repo resolves for the Lisp that runs it
               ;; (cl-repository#657).
               (:version "js-bridge-backend-miser" "0.2.0")
               "unicode-backend-cl-unicode")
  ;; cl-repo bundle --target emscripten/wasm32, for ../pwa-packaging: what the worker calls
  ;; by name, and the file that puts the JavaScript halves of the systems into the bundle.
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("web-worker-board:start" "web-worker-board:entry")
                                  :after-load "web/js-modules.lisp")))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "run")
               (:file "board")))
