(defsystem "harness-demos-ui-impeller-widgets"
  :version "0.1.0"
  :description "Demo of ui-backend-impeller 0.1.0 (slice UI3 of the self-drawn Impeller backend, cl-stack#1238): the UI gallery unchanged, an application of its own used with pointer, wheel and keys, an agent at work in the same window from another thread, ui-layout's tree layout, node props and node facts, and a video made of frames read back from a hidden window"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-impeller" "0.1.0")
               (:version "ui-protocol" "0.12.0")
               "ui-protocol/gallery"
               (:version "ui-layout" "0.2.1")
               (:version "canvas-protocol" "0.17.0")
               (:version "policy-protocol" "0.6.1")
               (:version "log-protocol" "0.1.4")
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-lisp" "0.1.0")
               (:version "process-protocol" "0.18.0")
               (:version "process-backend-uiop" "0.8.0")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package") (:file "stage") (:file "plan") (:file "depot") (:file "visit") (:file "gallery") (:file "person") (:file "agent") (:file "demo") (:file "record")))
