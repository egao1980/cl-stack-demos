(defsystem "harness-demos-ui-mcp"
  :version "0.1.0"
  :description "Demo of the lisp-mcp 0.25.0 ui tools (lisp-mcp#148): an MCP client over stdio lists the ui-protocol runs of a spawned image, reads a tree, finds a button, clicks it, waits for a clock, follows the lisp-ui:// resource, and gets a read-only run's refusal, a policy's question and a vanished control as tool errors it can act on"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "lisp-mcp" "0.25.0")
               (:version "repl-protocol" "0.12.2")
               ;; installed for the spawned image, which loads the headless backend and the gallery
               (:version "ui-protocol" "0.3.0")
               "mcp-protocol" "mcp-backend-stdio" "bordeaux-threads" "alexandria")
  ;; repl-spawn images load slynk with ASDF from where the server finds it
  :properties (:cl-repo (:ci (:with ("slynk"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
