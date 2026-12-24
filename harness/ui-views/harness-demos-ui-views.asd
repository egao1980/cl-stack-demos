(defsystem "harness-demos-ui-views"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.7.0 (slice UV) on the headless backend: two view classes on one run with UI-VIEW-CLASSES, UI-VIEW-AS and UI-RUN-MIRRORS, a subtree view with :root and UI-VIEW-ROOT, per-view echo with UI-AUDIENCE-RULES, the :end frame of a run that quits, a view pushed its frames through MAKE-LOCAL-TRANSPORT, and :view-access with a :denied click explained by UI-EXPLAIN and UI-VIEW-DENIED on an attach"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.7.0")
               "ui-protocol/headless"
               "policy-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
