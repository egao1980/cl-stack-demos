(defsystem "harness-demos-ui-impeller-a11y"
  :version "0.1.0"
  :description "Demo of accessibility in ui-backend-impeller 0.3.0 (slice UI5 of the self-drawn Impeller backend, cl-stack#1240): a library's front desk in a hidden window on a private Windows desktop, read and used by a UI Automation client in a second process; a tree that is refused and a client that is refused; what accessibility costs; a video made of frames read back from the window; and a visible window in which a person checks it with Narrator"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-impeller" "0.3.0")
               (:version "ui-protocol" "0.16.0")
               (:version "canvas-protocol" "0.1.0")
               (:version "cl-stack-accesskit" "0.24.0.0")
               "cl-stack-accesskit/desktop"
               (:version "cl-stack-sdl3" "3.4.22.2")
               (:version "log-protocol" "0.1.4")
               (:version "image-protocol" "0.4.0")
               (:version "process-protocol" "0.18.0")
               (:version "process-backend-uiop" "0.8.0")
               "bordeaux-threads"
               "cffi")
  :serial t
  :pathname "src"
  :components ((:file "package") (:file "report") (:file "desk") (:file "stage") (:file "script") (:file "costs") (:file "demo") (:file "film") (:file "check")))
