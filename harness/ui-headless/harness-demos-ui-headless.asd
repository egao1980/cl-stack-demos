(defsystem "harness-demos-ui-headless"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.2.0 (U0) on its headless backend: the gallery programs through their scripts, the op log of a first mount and an update, a keyed reorder, UI-CALL and UI-SEND from another thread, RETRY-MESSAGE after redefining UI-UPDATE live, and A11Y-VIOLATIONS of the unlabelled program"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.2.0")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
