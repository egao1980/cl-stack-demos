(defsystem "harness-demos-web-worker-repl"
  :version "0.1.0"
  :description "A Common Lisp REPL as an installable web application: a ui-protocol program in a Lisp image in a web worker, with the debugger's restarts as buttons (cl-stack#1483)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-web-worker" "0.5.0")
               (:version "concurrency-protocol" "0.5.0")
               (:version "event-protocol" "0.2.2")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "json-protocol" "0.22.1")
               (:version "ui-protocol" "0.29.1")
               "ui-protocol/headless"
               (:version "ui-wire" "0.16.0"))
  ;; cl-repo bundle --target emscripten/wasm32: what the worker calls by name. Level 1 is the
  ;; most that Miser strips and keeps EVAL.
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("web-worker-repl:start" "web-worker-repl:entry"
                                                   "web-worker-repl:save")
                                  :strip-level 1
                                  :after-load "web/js-modules.lisp")))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "evaluator")
               (:file "program")
               (:file "run"))
  :in-order-to ((test-op (test-op "harness-demos-web-worker-repl/tests"))))

(defsystem "harness-demos-web-worker-repl/tests"
  :depends-on ("harness-demos-web-worker-repl" "rove")
  :serial t
  :pathname "tests"
  :components ((:file "package")
               (:file "evaluator-test")
               (:file "program-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
