(defsystem "harness-demos-mime-message-limit"
  :version "0.1.0"
  :description "parse-mime stops reading a message that is too large"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mime-protocol" "0.7.0") "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
