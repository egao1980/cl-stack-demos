(defsystem "harness-demos-serdes-events"
  :version "0.1.0"
  :description "Demo of yaml-protocol 0.11.0 (yaml-protocol#47): serdes-protocol events for :yaml. The same document as :json and :yaml gives the same events; a pull parser reads one key and stops; anchors, << merges, several documents and tags as events; one JSON-PARSE-LIMIT-ERROR handler for both formats with the caller's retry restart; a recursive alias and broken text as YAML-PARSE-ERROR"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "yaml-protocol" "0.11.0")
               (:version "serdes-protocol" "0.5.0")
               (:version "json-protocol" "0.15.0")
               (:version "json-backend-jzon" "0.12.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
