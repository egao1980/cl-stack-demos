(defsystem "harness-demos-ui-app"
  :version "0.1.0"
  :description "One application, a ticket desk, written once against ui-protocol and shown on every UI backend: headless, a terminal, native widgets (IUP) and a webview window. The same session on each, recorded as tree text, terminal screens and PNG frames; the desk driven by an MCP client and by a model that is given read, find and act tools, under a policy that asks a person before a ticket is deleted"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.9.0")
               "ui-protocol/headless"
               (:version "canvas-protocol" "0.9.1")
               ;; the desk over MCP: lisp-mcp is the server, this system its client
               (:version "lisp-mcp" "0.29.0")
               (:version "repl-protocol" "0.14.5")
               (:version "mcp-protocol" "0.9.0")
               (:version "mcp-backend-stdio" "0.5.0")
               (:version "ui-backend-tui" "0.1.0")
               (:version "ui-backend-iup" "0.1.1")
               (:version "cl-stack-iup" "4.0.0.2")
               (:version "ui-backend-webview" "0.1.0")
               "ui-backend-webview/window"
               (:version "cl-stack-webview" "0.12.0.1")
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-lisp" "0.1.0")
               (:version "logic-protocol" "0.9.0")
               (:version "logic-backend-datalog" "0.8.1")
               (:version "policy-protocol" "0.6.1")
               (:version "log-protocol" "0.1.4")
               (:version "ai-agent-protocol" "0.25.3")
               (:version "llm-protocol" "0.14.0")
               (:version "llm-protocol-anthropic" "0.9.0")
               (:version "http-backend-async" "0.2.27")
               "event-backend-libuv"
               (:version "html-protocol" "0.1.0")
               (:version "json-protocol" "0.2.1")
               "cffi"
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "browser-protocol/record"
               (:version "process-protocol" "0.8.0")
               (:version "process-backend-uiop" "0.7.1")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "desk")
               (:file "session")
               (:file "stages")
               (:file "agent")
               (:file "mcp")
               (:file "main")))
