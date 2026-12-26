(defsystem "harness-demos-ui-impeller-text"
  :version "0.1.0"
  :description "Demo of text input in ui-backend-impeller 0.2.0 (slice UI4 of the self-drawn Impeller backend, cl-stack#1239): an order form filled in through SDL's own event queue in a hidden window, with selections, a clipboard double, right-to-left text, a scripted composition, undo, a chord bound by a rule, a secret and an agent; a video made of frames read back from the window; and a visible window in which a person checks their own input method"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-impeller" "0.2.0")
               (:version "ui-protocol" "0.16.0")
               (:version "cl-stack-sdl3" "3.4.22.2")
               (:version "logic-protocol" "0.10.0")
               (:version "policy-protocol" "0.6.1")
               (:version "log-protocol" "0.1.4")
               (:version "image-protocol" "0.4.0")
               (:version "process-protocol" "0.18.0")
               (:version "process-backend-uiop" "0.8.0")
               "bordeaux-threads"
               "cffi")
  :serial t
  :pathname "src"
  :components ((:file "package") (:file "stage") (:file "queue") (:file "order") (:file "script") (:file "agent") (:file "demo") (:file "record") (:file "check")))
