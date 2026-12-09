(defsystem "harness-demos-xml-xpath"
  :version "0.2.0"
  :description "Demo of xml-protocol 0.3.1's XPath 1.0 on xml-backend-native 0.1.2: a book catalogue with a default namespace and prefixes, XPATH-SELECT with predicates, following:: and variables, XPATH-VALUE count / string / boolean / sum with their types and :as, a compiled expression reused, the USE-VALUE and STORE-VALUE restarts for an unbound prefix and variable, each signalled once per name (xml-protocol#20), the same expressions through lxml (libxml2) via uv, and string(0.1 + 0.2): the XPath 1.0 text against libxml2"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "xml-protocol" "0.3.1")
               (:version "xml-backend-native" "0.1.2")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
