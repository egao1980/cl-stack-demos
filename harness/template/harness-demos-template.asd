(defsystem "harness-demos-template"
  :version "0.1.1"
  :description "Demo of template-backend-mustache 0.3.1 on template-protocol 0.13.0: a Mustache page with partials from a string loader, a section over a list, a lambda, a parent with a block override, HTML escaping; true/false/null/missing output; an :undefined :strict environment; alists vs template-dict; TEMPLATE-SYNTAX-ERROR on an unclosed section and TEMPLATE-NOT-FOUND answered with USE-VALUE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "template-backend-mustache" "0.3.1")
               (:version "template-protocol" "0.13.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
