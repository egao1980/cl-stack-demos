(defsystem "harness-demos-matrix-encryption"
  :version "0.1.0"
  :description "An encrypted Matrix room between three devices, on cl-stack-vodozemac"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-vodozemac" "0.12.0.2") "encoding-protocol")
  :pathname "src"
  :components ((:file "demo")))
