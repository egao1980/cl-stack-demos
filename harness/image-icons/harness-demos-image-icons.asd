(defsystem "harness-demos-image-icons"
  :version "0.1.0"
  :description "Demo of icon files in image-protocol 0.5.0 and image-backend-lisp 0.2.0: one 1024 pixel logo to app.ico and app.icns, both read back, and what a file or a size the formats cannot hold signals"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "image-protocol" "0.5.0")
               (:version "image-backend-lisp" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
