(defsystem "harness-demos-json-partial"
  :version "0.1.0"
  :description "Demo of json-protocol 0.16.0 (json-protocol#93): an LLM-style JSON reply decoded chunk by chunk with :PARTIAL T on jzon and yason, JSON-SYNTAX-ERROR with position and cause, the CLOSE-DOCUMENT restart, the serdes facade and the jzon event parser in :PARTIAL mode, and what is never closed"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "json-protocol" "0.16.0")
               (:version "json-backend-jzon" "0.13.0")
               (:version "json-backend-yason" "0.13.0")
               (:version "serdes-protocol" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
