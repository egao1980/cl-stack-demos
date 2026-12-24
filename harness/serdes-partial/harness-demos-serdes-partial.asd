(defsystem "harness-demos-serdes-partial"
  :version "0.1.0"
  :description "Demo of serdes-protocol 0.6.0 (serdes-protocol#47, #48): reference events (:aliases :reference, :anchor / :reference) rebuilding shared and circular structure, and partial documents (decode :partial t, the CLOSE-DOCUMENT restart, SERDES-SYNTAX-ERROR, event parsers with :partial t and EVENT-PARSER-INCOMPLETE), shown through a small bracket-list format written the way a backend author would"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "serdes-protocol" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "tiny-format")
               (:file "demo")))
