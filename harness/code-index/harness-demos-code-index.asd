(defsystem "harness-demos-code-index"
  :version "0.2.0"
  :description "Demo of lisp-mcp's code index (egao1980/lisp-mcp#91, #93) on a generated root of 40 repositories: edit, source-find-definitions, source-find-references and source-packages, cold and warm, through the tools in process; the index kept on disk (--index-cache) across server restarts; an unreadable file, a stale index file, and a path outside the root with a restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; 0.29.0 (#93): :index-cache
  :depends-on ((:version "lisp-mcp" "0.29.0")
               "mcp-protocol"
               "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
