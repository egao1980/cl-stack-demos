;;;; Dependency carrier for the WebAssembly study (cl-stack#1473): `cl-repo sync`
;;;; here fetches the source closure of the stack libraries tried in the worker.
(defsystem "harness-demos-wasm-worker"
  :version "0.1.0"
  :description "Stack libraries loaded into the Miser world that answers a page from a web worker"
  :license "MIT"
  ;; No Lisp files of its own: `cl-repo sync` here fetches the source closure
  ;; that build.ps1 hands to the WebAssembly VM.
  :depends-on ("json-protocol" "json-backend-jzon" "log-protocol" "html-protocol"
               "cl-stack-pathlib" "toml-protocol" "datetime-protocol" "event-protocol"
               "http-protocol" "policy-protocol"
               ;; The UI probe (libs/probe-ui.lisp): a run and the wire's two ends.
               "ui-protocol" "ui-wire"
               ;; cl-stack-unicode picks this backend on Miser; the closure is
               ;; resolved for the build machine's Lisp, which picks another.
               "unicode-backend-cl-unicode"))
