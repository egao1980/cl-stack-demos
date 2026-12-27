(defsystem "harness-demos-ui-rendered"
  :version "0.1.0"
  :description "Demo of ui-backend-rendered 0.1.0 (slice UIR, cl-stack#1214): one program of the UI gallery on two hosts, a small one that writes SVG and an Impeller window, with the same script on both"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-rendered" "0.1.0")
               (:version "ui-backend-impeller" "0.5.0")
               (:version "ui-protocol" "0.29.0")
               "ui-protocol/gallery"
               (:version "canvas-protocol" "0.21.0")
               (:version "canvas-backend-svg" "0.7.0")
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-lisp" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package") (:file "host") (:file "demo")))
