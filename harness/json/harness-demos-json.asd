(asdf:defsystem "harness-demos-json"
  :version "0.1.0"
  :description "Decode duplicate JSON names with Jzon and Yason"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "json-protocol" "0.6.0")
               (:version "json-backend-jzon" "0.6.0")
               (:version "json-backend-yason" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
