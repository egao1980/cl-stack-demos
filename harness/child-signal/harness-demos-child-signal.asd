(defsystem "harness-demos-child-signal"
  :version "0.1.0"
  :description "Checked demo of explicit child signalling (process-protocol 0.13.0 / process-backend-uiop 0.5.0, process-protocol#14): kill :signal :int to a child owned by the demo, :force t ignored, :signal with :tree t to the process group, process-group-error with continue, and process-signal-error with use-value"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.13.0")
               (:version "process-backend-uiop" "0.5.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
