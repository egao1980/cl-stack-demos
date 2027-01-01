(defsystem "harness-demos-http-fetch"
  :version "0.2.0"
  :description "Demo of http-backend-fetch 0.3.0: HTTP requests of a Lisp image in a web worker, in a browser (web/) and with the loopback bridge standing in for the browser: a JSON document, a binary download, a streamed response, a request the browser refuses and options it does not leave to a script, each as its condition, and the browser's cache mode"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-http-fetch/app"
               (:version "http-backend-fetch" "0.3.0")
               ;; For the browser's world: the facade depends on it on Miser only, and
               ;; cl-repo resolves for the Lisp that runs it (cl-repository#657).
               (:version "js-bridge-backend-miser" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "demo")))

;;; The application: what is in the .wasm. It names the facade and protocols, no backend.
(defsystem "harness-demos-http-fetch/app"
  :depends-on ((:version "cl-stack-web-worker" "0.4.2")
               (:version "http-protocol" "0.17.0")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "json-protocol" "0.22.0")
               (:version "encoding-protocol" "0.26.1")
               (:version "cl-stack-config" "0.3.2"))
  :pathname "src"
  :components ((:file "app")))
