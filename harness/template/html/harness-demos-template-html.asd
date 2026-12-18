(defsystem "harness-demos-template-html"
  :version "0.5.1"
  :description "Demo of template-backend-html 0.7.0 (T2) on template-protocol 0.13.0: one :jinja-html page through the markup and html-protocol nodes emitters, escaping by position, safe-html passthrough, the XML emitter, TEMPLATE-SYNTAX-ERROR for an element left open in a control block (line of the open tag), TEMPLATE-UNSUPPORTED-EMITTER answered with USE-VALUE; 0.2.0: URL scheme check through a policy-protocol policy (hostile javascript: neutralised, https kept, per-environment and element-scoped policies, safe-url, UNSAFE-URL answered with USE-VALUE); 0.3.0: the URL check on hand-written IR, safe-html with + and ~ (Jinja Markup), an error position after a comment; 0.4.0: jinja2.ext.i18n under :jinja-html, template-protocol 0.10.0 :rest-keywords; 0.5.0: safe values by context (html-protocol 0.6.0 safe-in-context-p, safe-markup, escape-markup, markup-concat); 0.5.1: operator generics take the syntax first (template-protocol 0.13.0)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "template-backend-html" "0.7.0")
               (:version "html-protocol" "0.7.1")
               (:version "template-backend-jinja" "0.12.0")
               (:version "template-protocol" "0.13.0")
               (:version "policy-protocol" "0.6.1")
               (:version "i18n-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
