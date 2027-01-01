;;;; The worlds of the WebAssembly study (cl-stack#1473).
(defsystem "harness-demos-wasm-worker"
  :version "0.2.0"
  :description "The Lisp side of a page that is answered from a web worker, without any library"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; cl-repo bundle --target emscripten/wasm32 (build.sh) makes a world of each system here.
  ;; Level 1 keeps the compiler: this one evaluates what the page sends. It drops docstrings
  ;; and source locations, which name directories of the build machine.
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("wasm-hello:serve")
                                  :strip-level 1)))
  :pathname "hello"
  :components ((:file "app")))

;;; Ten stack libraries.
(defsystem "harness-demos-wasm-worker/libraries"
  :depends-on ("json-protocol" "json-backend-jzon" "log-protocol" "html-protocol"
               "toml-protocol" "cl-stack-pathlib" "datetime-protocol" "event-protocol"
               "policy-protocol" "http-protocol"))

;;; JSON requests: what an application would do. build.sh saves it at each stripping level.
(defsystem "harness-demos-wasm-worker/json"
  :depends-on ("harness-demos-wasm-worker/libraries")
  :properties (:cl-repo (:bundle (:name "app-json"
                                  :keep-functions ("wasm-hello-json:serve")
                                  :strip-level 3)))
  :pathname "hello"
  :components ((:file "app-json")))

;;; The first world with the libraries: with ASDF and the compiler.
(defsystem "harness-demos-wasm-worker/eval-libs"
  :depends-on ("harness-demos-wasm-worker/json" "harness-demos-wasm-worker")
  :properties (:cl-repo (:bundle (:name "app-eval-libs"
                                  :keep-functions ("wasm-hello:serve")
                                  :strip-level 1))))

;;; What works on that VM: libs/probes.lisp runs before the world is saved, and its output is
;;; what this one is for.
(defsystem "harness-demos-wasm-worker/probes"
  :depends-on ("harness-demos-wasm-worker/libraries" "ui-protocol" "ui-protocol/headless"
               "ui-wire" "ui-wire/conformance")
  :properties (:cl-repo (:bundle (:name "probes"
                                  :keep-functions ("json-protocol:encode")
                                  :after-load "libs/probes.lisp"))))
