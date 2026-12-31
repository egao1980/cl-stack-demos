;;;; Dependency carrier for the two WebAssembly pages (cl-stack#1483): `cl-repo sync`
;;;; here fetches the source closure that build.ps1 hands to the WebAssembly VM.
(defsystem "harness-demos-wasm-pages"
  :version "0.1.0"
  :description "Two static pages whose Lisp side is a Miser world in a web worker: a one-line REPL, and a ui-protocol app whose page is a ui-wire view end"
  :license "MIT"
  ;; No Lisp files of its own: todo/app.lisp is loaded into the world on the wasm VM.
  :depends-on ("ui-protocol"
               "ui-wire"
               ;; cl-stack-unicode picks this backend on Miser; the closure is
               ;; resolved for the build machine's Lisp, which picks another.
               "unicode-backend-cl-unicode"))
