(defsystem "harness-demos-locale"
  :version "0.1.0"
  :description "Locale identity with locale-protocol: canonical tags, OS discovery, Accept-Language negotiation and locale parameters for explicit l10n arguments"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "locale-protocol" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
