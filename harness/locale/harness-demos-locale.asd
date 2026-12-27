(defsystem "harness-demos-locale"
  :version "0.3.0"
  :description "Locale identity with locale-protocol: canonical tags, OS discovery, Accept-Language negotiation, locale parameters for explicit l10n arguments, text encoding and line end"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "locale-protocol" "0.3.0") (:version "datetime-protocol" "0.11.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
