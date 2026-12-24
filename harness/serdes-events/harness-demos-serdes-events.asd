(defsystem "harness-demos-serdes-events"
  :version "0.2.0"
  :description "Demo of yaml-protocol 0.12.0 (yaml-protocol#47, #63, #64): serdes-protocol events for :yaml. The same document as :json and :yaml gives the same events; a pull parser reads one key and stops; anchors, << merges, several documents and tags as events; one JSON-PARSE-LIMIT-ERROR handler for both formats with the caller's retry restart; :aliases :reference events rebuilt into the shared and circular graph DECODE gives; partial documents through :partial t, YAML-SYNTAX-ERROR and the CLOSE-DOCUMENT restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "yaml-protocol" "0.12.0")
               (:version "serdes-protocol" "0.6.0")
               (:version "json-protocol" "0.16.0")
               (:version "json-backend-jzon" "0.13.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
