(defsystem "harness-demos-lisp-mcp-interface"
  :version "0.1.0"
  :description "Demo of lisp-mcp 0.31.0 (egao1980/lisp-mcp#153): the exported in-process interface. A host walks the tool catalog, runs tools on its own state with no MCP hop, reads arguments with lisp-mcp's readers and recovers from BAD-ARGUMENT with a restart, then CLOSE-STATE kills a spawned image"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "lisp-mcp" "0.31.0")
               "bordeaux-threads"
               "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
