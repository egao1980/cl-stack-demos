(defsystem "harness-demos-canvas-csp"
  :version "0.2.0"
  :description "canvas-protocol 0.8.0 style-src demo: engine SVG with a <style> block reported as :inline-style-element, PAGE refusing it with canvas-csp-error and the strip-violations restart, a server CSP with a nonce or a sha256 hash letting it through (:csp), CSP Level 3 rules ('unsafe-inline' ignored next to a nonce, 'unsafe-hashes' for style attributes), each verdict checked against headless Chrome's securitypolicyviolation events; el refusing <style> at construction unless *canvas-csp* allows it"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "canvas-protocol" "0.8.0")
               (:version "html-protocol" "0.1.2")
               (:version "crypto-protocol" "0.2.0")
               (:version "crypto-backend-ironclad" "0.2.1")
               (:version "encoding-protocol" "0.2.0")
               (:version "browser-protocol" "0.4.0") "browser-protocol/launch")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
