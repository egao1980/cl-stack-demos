(defsystem "harness-demos-lisp-mcp-ui-capture"
  :version "0.1.0"
  :description "Demo of lisp-mcp 0.32.0 ui-capture as MCP image content (lisp-mcp#151): an MCP client over stdio captures a UI run of a spawned image and gets a PNG image block, decodes it and checks its pixels; an image with no PNG encoder answers in text; a run without :capture is a tool error the client recovers from with a restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "lisp-mcp" "0.32.0")
               (:version "repl-protocol" "0.14.5")
               ;; installed for the spawned image: the headless backend, the gallery
               (:version "ui-protocol" "0.9.2")
               ;; the client decodes the PNG; the spawned image encodes it
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-lisp" "0.1.0")
               (:version "encoding-protocol" "0.21.0")
               (:version "mcp-protocol" "0.9.0")
               "mcp-backend-stdio" "alexandria")
  ;; repl-spawn images load slynk with ASDF from where the server finds it
  :properties (:cl-repo (:ci (:with ("slynk"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
