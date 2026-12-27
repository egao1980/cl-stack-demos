(defsystem "harness-demos-open-url"
  :version "0.1.0"
  :description "Checked demo of open-url (process-protocol 0.19.0, process-protocol#64): the URL as one argument, refused schemes and syntax, :schemes, url-opener-error with use-value; a recorder stands in for the browser"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.19.0")
               (:version "process-backend-uiop" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
