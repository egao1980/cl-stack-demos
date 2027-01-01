;;;; harness-demos-wasm-threads.asd -- what the suites' world needs.

(defsystem "harness-demos-wasm-threads"
  :version "0.1.0"
  :description "The suites of our concurrency libraries on Miser's WebAssembly VM with threads"
  :license "MIT"
  ;; No Lisp files of its own: `cl-repo sync` here fetches the source closure that
  ;; build.ps1 loads into the world.
  :depends-on ((:version "concurrency-protocol" "0.5.0")
               (:version "cl-stack-executors" "0.3.0")
               (:version "atomic-protocol" "0.2.0")
               "event-protocol" "blackbird" "rove" "rove-fixtures"
               ;; atomic-protocol and Rove need these on Miser; the closure is resolved
               ;; for the build machine's Lisp, on which they do not.
               "bordeaux-threads" "dissect" "trivial-gray-streams"))
