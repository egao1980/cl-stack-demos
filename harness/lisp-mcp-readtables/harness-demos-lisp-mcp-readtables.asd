(defsystem "harness-demos-lisp-mcp-readtables"
  :version "0.1.1"
  :description "Demo of lisp-mcp 0.24.1 (egao1980/lisp-mcp#135, #137): a file in other readtables' syntax (in-readtable, an eval-when readtable switch, #w WAT, #? strings, [ ] and { }) outlined, checked and edited through the tools in process, its regions kept byte for byte; a region the rule cannot close is refused"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "lisp-mcp" "0.24.1")
               (:version "lisp-source-protocol" "0.5.1")
               "mcp-protocol"
               "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
