(defsystem "harness-demos-canvas-wasm"
  :description "A Canvas plot with a replaceable browser-side WebAssembly transform"
  :version "0.1.0"
  :license "MIT"
  :depends-on ((:version "canvas-protocol" "0.8.0")
               (:version "rpc-backend-htmx/canvas" "0.7.0")
               (:version "middleware-cross-origin" "0.1.0")
               "http-server-protocol" "http-server-backend-hunchentoot"
               "sse-protocol" "crypto-backend-ironclad"
               (:version "wasm-protocol" "0.18.0")
               "concurrency-protocol"
               "sse-backend-clack")
  :serial t
  :components ((:file "src/chart"))
  :in-order-to ((test-op (test-op "harness-demos-canvas-wasm/tests"))))

(defsystem "harness-demos-canvas-wasm/tests"
  :depends-on ("harness-demos-canvas-wasm" "wasm-backend-lisp" "rove")
  :components ((:file "tests/chart"))
  :perform (test-op (operation system)
             (unless (uiop:symbol-call :rove :run system)
               (error "Canvas Wasm tests failed"))))
