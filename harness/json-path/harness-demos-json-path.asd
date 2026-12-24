(defsystem "harness-demos-json-path"
  :version "0.1.0"
  :description "Demo of json-path 0.1.0: RFC 9535 JSONPath over the json-protocol mapping. Child, descendant, slice and filter selectors on the RFC bookstore, normalized paths, the five standard functions with I-Regexp, null against false, a compiled path reused over alists and hash tables, and JSON-PATH-SYNTAX-ERROR with its position, recovered by the caller's USE-VALUE restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "json-path" "0.1.0")
               (:version "json-protocol" "0.14.0")
               (:version "json-backend-jzon" "0.12.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
