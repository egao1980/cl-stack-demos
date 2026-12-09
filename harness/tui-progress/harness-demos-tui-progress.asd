(defsystem "harness-demos-tui-progress"
  :version "0.1.0"
  :description "Demo of tui-protocol 0.3.0's widgets: DO-PROGRESS on a plain (non-TTY) stream, FORMAT-METER strings as tqdm prints them, PRINT-TABLE at 80 and 40 columns in two rich box styles, and a headless PROGRESS-GROUP screen"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "tui-protocol" "0.3.0")
               (:version "tui-protocol/widgets" "0.3.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
