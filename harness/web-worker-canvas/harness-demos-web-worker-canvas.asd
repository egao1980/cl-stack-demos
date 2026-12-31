(defsystem "harness-demos-web-worker-canvas"
  :version "0.1.0"
  :description "A chart that a Lisp image in a web worker draws on an HTML canvas: canvas-protocol draw lists through canvas-backend-html (cl-stack#1513)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-web-worker" "0.4.1")
               (:version "js-bridge-protocol" "0.1.0")
               (:version "canvas-protocol" "0.22.0")
               (:version "canvas-backend-html" "0.1.0")
               (:version "json-protocol" "0.22.0")
               ;; For the browser's world: the facade and cl-stack-unicode depend on these on
               ;; Miser only, and cl-repo resolves for the Lisp that runs it
               ;; (cl-repository#657).
               (:version "js-bridge-backend-miser" "0.1.0")
               "unicode-backend-cl-unicode")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "app")))
