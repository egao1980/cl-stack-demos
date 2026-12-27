(defsystem "harness-demos-webview-linux"
  :version "0.1.0"
  :description "Demo of cl-stack-webview 0.12.0.3 on Linux: two WebKitGTK windows one after the other, title and size, a capture, a capture that ends at its time limit, a window refused on another thread, and a failing thunk with its CONTINUE restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-webview" "0.12.0.3")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
