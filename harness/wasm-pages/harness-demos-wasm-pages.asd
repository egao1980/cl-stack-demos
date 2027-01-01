;;;; Dependency carrier for the two WebAssembly pages (cl-stack#1483): `cl-repo sync`
;;;; here fetches the source closure that build.ps1 hands to the WebAssembly VM.
(defsystem "harness-demos-wasm-pages"
  :version "0.2.0"
  :description "Two static pages whose Lisp side is a Miser world in a web worker: a one-line REPL, and a ui-protocol app whose page is a ui-wire view end"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-wasm-pages/repl" "harness-demos-wasm-pages/todo"))

;;; cl-repo bundle --target emscripten/wasm32 (build.sh) makes a world of each of these two.
;;; The REPL is not stripped: it evaluates what is typed.
(defsystem "harness-demos-wasm-pages/repl"
  ;; Level 1 keeps the compiler: the REPL evaluates what is typed. It drops docstrings and
  ;; source locations, which name directories of the build machine.
  :properties (:cl-repo (:bundle (:name "repl"
                                  :keep-functions ("wasm-hello:serve")
                                  :strip-level 1)))
  :pathname "repl"
  :components ((:file "app")))

(defsystem "harness-demos-wasm-pages/todo"
  :depends-on ((:version "ui-protocol" "0.29.1") "ui-protocol/headless"
               (:version "ui-wire" "0.16.0"))
  :properties (:cl-repo (:bundle (:name "todo"
                                  :keep-functions ("wasm-todo:serve")
                                  :after-load "todo/js-files.lisp")))
  :pathname "todo"
  :components ((:file "app")))
