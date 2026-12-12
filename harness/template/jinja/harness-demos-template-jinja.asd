(defsystem "harness-demos-template-jinja"
  :version "0.4.0"
  :description "Demo of template-backend-jinja 0.6.0 on template-protocol 0.7.0: a Jinja layout and a child page (extends, block, super(), self.title(), a child top-level set), include of a partial per list element, a list include with fallback, ignore missing; a macro library imported as a module and by from-import, call blocks, a macro passed as a value, extends of a variable; Jinja name lookup (an included template calls the includer's macros, loop hidden from includes, a local shadows a macro); compiled = interpreted = Jinja 3.1.6; TEMPLATE-NOT-FOUND answered with USE-VALUE and CONTINUE (include, extends, import), a block defined twice, a private from-import, a self-include stopped by :include-depth; self.b() of an ancestor block, include without context, plain vs scoped blocks, super() with no parent (TEMPLATE-UNDEFINED-ERROR from the core + CONTINUE), an unknown callee (TEMPLATE-UNDEFINED-ERROR + USE-VALUE)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "template-backend-jinja" "0.6.0")
               (:version "template-protocol" "0.7.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
