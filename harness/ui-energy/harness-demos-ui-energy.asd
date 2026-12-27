;;;; The home energy showcase. The model has no UI; the views have no arithmetic.

(defsystem "harness-demos-ui-energy/model"
  :version "0.1.0"
  :description "A made-up home for one day: roof, battery, car, house, grid and hourly prices, and the plan for the car. No UI, no clock of its own"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "optimize-protocol" "0.13.0")
               (:version "optimize-backend-simplex" "0.4.0")
               "bordeaux-threads")
  :serial t
  :pathname "model"
  :components ((:file "package") (:file "day") (:file "plan") (:file "words") (:file "home")))

(defsystem "harness-demos-ui-energy/picture"
  :version "0.1.0"
  :description "What flows in an hour, in words and as a canvas-protocol draw list. No UI"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-ui-energy/model"
               (:version "canvas-protocol" "0.21.0"))
  :serial t
  :pathname "picture"
  :components ((:file "package") (:file "flows") (:file "picture")))

(defsystem "harness-demos-ui-energy"
  :version "0.1.0"
  :description "Home energy: one model shown at once as a web page and in an Impeller window"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-ui-energy/picture"
               (:version "ui-protocol" "0.29.0")
               (:version "policy-protocol" "0.9.0")
               (:version "canvas-backend-svg" "0.7.0")
               (:version "ui-backend-webview" "0.10.0")
               (:version "ui-backend-impeller" "0.4.1"))
  :serial t
  :pathname "src"
  :components ((:file "package") (:file "parts") (:file "assistant") (:file "app") (:file "views"))
  :in-order-to ((test-op (test-op "harness-demos-ui-energy/tests"))))

(defsystem "harness-demos-ui-energy/film"
  :version "0.1.0"
  :description "A person's hand in both views, and the pictures and the film made with it"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-ui-energy"
               (:version "browser-protocol" "0.5.0")
               "browser-protocol/launch"
               "image-protocol"
               (:version "image-backend-lisp" "0.1.0")
               "process-protocol")
  :serial t
  :pathname "film"
  :components ((:file "package") (:file "stage") (:file "film") (:file "demo")))

(defsystem "harness-demos-ui-energy/model-tests"
  :version "0.1.0"
  :description "Tests of what has no UI: the model, its plan and the picture of the flow"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-ui-energy/picture"
               (:version "rove" "0.16.3"))
  :serial t
  :pathname "tests"
  :components ((:file "package") (:file "model-test") (:file "picture-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))

(defsystem "harness-demos-ui-energy/tests"
  :version "0.1.0"
  :description "All tests: those without a UI, and those of both views together"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-ui-energy/film"
               (:version "rove" "0.16.3"))
  :serial t
  :pathname "tests"
  :components ((:file "views-package") (:file "views-test"))
  :in-order-to ((test-op (test-op "harness-demos-ui-energy/model-tests")))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
