(defsystem "harness-demos-web-worker-app"
  :version "0.5.0"
  :description "Demo of cl-stack-web-worker 0.5.1, js-bridge-protocol 0.2.0 and js-bridge-backend-miser 0.3.0 (cl-stack#1478, cl-stack#1505, cl-stack-web-worker#8): a small application on the web-worker facade, in a browser (web/) and with the loopback bridge standing in for the page: a call from the page, a call to JavaScript, a timer as a later message, operations that wait and the order of their answers, configuration from the page, a log record in the console, failures as conditions with restarts, and the rules for what may load"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-web-worker-app/app"
               "cl-stack-web-worker/load-policy"
               (:version "js-bridge-protocol" "0.2.0")
               (:version "json-protocol" "0.22.0")
               (:version "event-protocol" "0.11.0")
               (:version "log-protocol" "0.4.1")
               (:version "cl-stack-config" "0.3.2")
               (:version "policy-protocol" "0.9.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))

;;; The application: what is in the .wasm. It names the facade and nothing below it.
(defsystem "harness-demos-web-worker-app/app"
  :depends-on ((:version "cl-stack-web-worker" "0.5.1")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "concurrency-protocol" "0.5.0")
               (:version "event-protocol" "0.11.0")
               (:version "log-protocol" "0.4.1")
               (:version "cl-stack-config" "0.3.2"))
  ;; cl-repo bundle --target emscripten/wasm32: what worker.js calls by name, and the file
  ;; that puts the JavaScript halves of the loaded systems into the bundle.
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("web-worker-app:start" "web-worker-app:entry")
                                  :after-load "web/js-modules.lisp")))
  :serial t
  :pathname "src"
  :components ((:file "app-package")
               (:file "app")))

;;; For web/node-test.js: the application, whole, and two functions that meet known defects.
(defsystem "harness-demos-web-worker-app/probes"
  :depends-on ("harness-demos-web-worker-app/app")
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("web-worker-app:start" "web-worker-app:entry")
                                  :strip-level 0)))
  :pathname "web"
  :components ((:file "probes")))
