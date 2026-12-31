(defsystem "harness-demos-web-worker-app"
  :version "0.1.0"
  :description "Demo of cl-stack-web-worker 0.1.0 and js-bridge-protocol 0.1.0 (cl-stack#1478): a small application on the web-worker facade, with the loopback bridge standing in for the page: a call from the page, a call to JavaScript, a timer as a later message, configuration from the page, a log record in the console, failures as conditions with restarts, and the rules for what may load"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-web-worker" "0.1.0")
               "cl-stack-web-worker/load-policy"
               (:version "js-bridge-protocol" "0.1.0")
               (:version "json-protocol" "0.22.0")
               (:version "event-protocol" "0.11.0")
               (:version "log-protocol" "0.4.1")
               (:version "cl-stack-config" "0.3.2")
               (:version "policy-protocol" "0.9.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "app")
               (:file "demo")))
