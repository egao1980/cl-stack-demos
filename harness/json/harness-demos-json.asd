(asdf:defsystem "harness-demos-json"
  :version "0.5.0"
  :description "JSON with Jzon and Yason: duplicate names, error translation, HTTP bodies, key order, decode-all"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "json-protocol" "0.18.0")
               (:version "json-backend-jzon" "0.12.0")
               (:version "json-backend-yason" "0.13.0")
               "json-protocol/http"
               "serdes-protocol"
               "http-protocol"
               "encoding-protocol"
               "trivial-gray-streams")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "errors")
               (:file "mapping")
               (:file "decode-all")))
