(defsystem "harness-demos-template-jinja"
  :version "0.7.0"
  :description "Demo of template-backend-jinja 0.12.0 on template-protocol 0.13.0 and i18n-protocol 0.2.0: a Jinja layout and a child page (extends, block, super(), self.title(), a child top-level set), include of a partial per list element, a list include with fallback, ignore missing; a macro library imported as a module and by from-import, call blocks, a macro passed as a value, extends of a variable; Jinja name lookup (an included template calls the includer's macros, loop hidden from includes, a local shadows a macro); compiled = interpreted = Jinja 3.1.6; TEMPLATE-NOT-FOUND answered with USE-VALUE and CONTINUE (include, extends, import), a block defined twice, a private from-import, a self-include stopped by :include-depth; self.b() of an ancestor block, include without context, plain vs scoped blocks, super() with no parent (TEMPLATE-UNDEFINED-ERROR from the core + CONTINUE), an unknown callee (TEMPLATE-UNDEFINED-ERROR + USE-VALUE); jinja2.ext.i18n: one page in de and ru (trans, pluralize, context strings, gettext globals) = Jinja 3.1.6, no catalog as TEMPLATE-RENDER-ERROR + USE-VALUE, I18N-MISSING-MESSAGE + USE-VALUE; 0.6.0: the center filter, keyword keys iterated as names, a map over many values stopped by :total-value-size and lifted with CONTINUE; 0.7.0: operators dispatch on the syntax (template-protocol 0.13.0): Python's rules under Jinja (true + 1, 1 == true, '%d items' % 3, '%(a)s' % d) = Jinja 3.1.6, the Lisp IR syntax refusing true + 1 (TEMPLATE-RENDER-ERROR + USE-VALUE), a small front end of the demo's own with a method on its syntax class"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "template-backend-jinja" "0.12.0")
               (:version "template-protocol" "0.13.0")
               (:version "i18n-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "i18n")
               (:file "budget")
               (:file "operators")))
