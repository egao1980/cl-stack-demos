(defsystem "harness-demos-ui-iup"
  :version "0.1.0"
  :description "Demo of ui-backend-iup 0.1.0 (ui-protocol 0.3.0 on IUP 4 native widgets, cl-stack-iup 4.0.0.1): every gallery program in a real native window, driven from a second thread by key path, its native state read back; the missing native library with its condition and restarts; UI-CAPTURE refused as unsupported"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-iup" "0.1.0")
               (:version "cl-stack-iup" "4.0.0.1")
               (:version "ui-protocol" "0.3.0")
               (:version "log-protocol" "0.1.4")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "canvas-protocol"
               "cffi"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
