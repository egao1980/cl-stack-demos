(defsystem "harness-demos-yaml"
  :version "0.1.0"
  :description "Demo of yaml-protocol 0.9.0 / 0.10.0: duplicate keys under :DUPLICATE-KEYS with CONTINUE / USE-VALUE, UTF-16 and UTF-32 input, YAML-UNSUPPORTED-VALUE-ERROR with USE-VALUE, key text shared with :json, YAML-BACKEND-MISSING with STORE-VALUE, Core schema integers and ~, merge keys, error positions"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "yaml-protocol" "0.10.0")
               (:version "json-protocol" "0.13.0")
               "encoding-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
