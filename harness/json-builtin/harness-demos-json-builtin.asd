(defsystem "harness-demos-json-builtin"
  :version "0.1.0"
  :description "Demo of json-protocol 0.17.0 (json-protocol#98): JSON decode and encode with no backend system loaded, through the built-in backend; limits, duplicate names, numbers as jzon reads and writes them, a syntax error closed with CLOSE-DOCUMENT"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "json-protocol" "0.17.0")
               (:version "serdes-protocol" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
