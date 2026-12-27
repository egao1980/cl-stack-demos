(defsystem "harness-demos-ui-impeller-windows"
  :version "0.1.0"
  :description "Demo of ui-backend-impeller 0.4.0 (slice UI6 of the self-drawn Impeller backend, cl-stack#1241): a walking club's program with two windows in one run, a tray as data, a file and texts dropped from the desktop, a rule that refuses a drop, a map a person draws on and an animated profile, a constrained layout, a tree and a table read as a client gets them; a script with self-checks and a video made of frames read back from both windows"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-impeller" "0.4.0")
               (:version "ui-protocol" "0.23.0")
               (:version "ui-layout" "0.4.0")
               (:version "canvas-protocol" "0.17.0")
               (:version "cl-stack-sdl3" "3.4.22.4")
               (:version "cl-stack-impeller" "1.4.0.3")
               (:version "logic-protocol" "0.10.0")
               (:version "log-protocol" "0.1.4")
               (:version "image-protocol" "0.4.0")
               (:version "process-protocol" "0.18.0")
               (:version "process-backend-uiop" "0.8.0")
               "cffi")
  :serial t
  :pathname "src"
  :components ((:file "package") (:file "report") (:file "map") (:file "club") (:file "stage")
               (:file "hand") (:file "client") (:file "script") (:file "demo") (:file "film")))
