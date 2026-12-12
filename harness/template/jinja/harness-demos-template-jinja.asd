(defsystem "harness-demos-template-jinja"
  :version "0.1.0"
  :description "Demo of template-backend-jinja 0.3.0 on template-protocol 0.4.0: a Jinja layout and a child page (extends, block, super(), self.title(), a child top-level set), include of a partial per list element, a list include with fallback, ignore missing; compiled = interpreted = Jinja 3.1.6; TEMPLATE-NOT-FOUND answered with USE-VALUE and CONTINUE, a block defined twice, a self-include stopped by :include-depth"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "template-backend-jinja" "0.3.0")
               (:version "template-protocol" "0.4.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
