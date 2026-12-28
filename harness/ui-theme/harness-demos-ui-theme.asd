(defsystem "harness-demos-ui-theme"
  :version "0.1.0"
  :description "Demo of theme-protocol 0.1.0 (cl-stack#1391): one token changed in a derived theme, seen in a page's canvas.css and in widgets drawn by ui-backend-rendered"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "theme-protocol" "0.1.0")
               (:version "canvas-protocol" "0.22.0")
               (:version "canvas-backend-svg" "0.7.0")
               (:version "ui-backend-rendered" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package") (:file "demo")))
