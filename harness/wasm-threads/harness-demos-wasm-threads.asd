;;;; harness-demos-wasm-threads.asd -- the worlds of the demo (cl-stack#1499).

(defsystem "harness-demos-wasm-threads"
  :version "0.2.0"
  :description "Threads, fibers and several images for Lisp in WebAssembly: what the pages of the demo call, and the suites of our concurrency libraries"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; cl-repo bundle --target emscripten/wasm32 (build.sh) makes a world of each of these.
  :depends-on ("harness-demos-wasm-threads/work" "harness-demos-wasm-threads/octets"
               "harness-demos-wasm-threads/two" "harness-demos-wasm-threads/suites"
               "harness-demos-wasm-threads/fibers"))

;;; Miser's own threads and fibers, no library. Level 1 keeps the compiler, because the probes
;;; are evaluated, and drops source locations, which name directories of the build machine.
(defsystem "harness-demos-wasm-threads/work"
  :depends-on ((:feature :miser "miser-thread") (:feature :miser "miser-fiber"))
  :properties (:cl-repo (:bundle (:name "work" :keep-functions ("work:run-file")
                                  :strip-level 1)))
  :pathname "built"
  :components ((:file "work")))

(defsystem "harness-demos-wasm-threads/octets"
  :depends-on ((:feature :miser "miser-thread") (:feature :miser "miser-ffi"))
  :properties (:cl-repo (:bundle (:name "octets" :keep-functions ("octets:run")
                                  :strip-level 1)))
  :pathname "built"
  :components ((:file "octets")))

(defsystem "harness-demos-wasm-threads/two"
  :depends-on ((:feature :miser "miser-thread") (:feature :miser "miser-fiber"))
  :properties (:cl-repo (:bundle (:name "app" :keep-functions ("wasm-two:respond")
                                  :strip-level 1)))
  :pathname "two"
  :components ((:file "app")))

;;; The browser has no files: built/immutable.lisp keeps ASDF from looking for them.
(defsystem "harness-demos-wasm-threads/suites"
  :depends-on ((:version "concurrency-protocol" "0.5.0")
               (:version "cl-stack-executors" "0.3.0")
               (:version "atomic-protocol" "0.2.0")
               "rove"
               "concurrency-protocol/conformance" "concurrency-protocol/tests"
               "cl-stack-executors/tests" "cl-stack-executors/promises/tests")
  :properties (:cl-repo (:bundle (:name "suites" :keep-functions ("suites:backend" "suites:run")
                                  :strip-level 1
                                  :after-load "built/immutable.lisp")))
  :pathname "built"
  :components ((:file "suites")))

(defsystem "harness-demos-wasm-threads/fibers"
  :depends-on ((:version "concurrency-protocol" "0.5.0")
               (:version "cl-stack-executors" "0.3.0")
               "event-protocol/promises")
  :properties (:cl-repo (:bundle (:name "fibers"
                                  :keep-functions ("fiber-demo:features" "fiber-demo:handle")
                                  :strip-level 1)))
  :pathname "fibers"
  :components ((:file "app")))
