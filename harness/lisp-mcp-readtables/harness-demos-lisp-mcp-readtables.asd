(defsystem "harness-demos-lisp-mcp-readtables"
  :version "0.2.0"
  :description "Demo of lisp-mcp (egao1980/lisp-mcp#135, #137, #201): a file in other readtables' syntax (in-readtable, an eval-when readtable switch, #w WAT, #? strings, [ ] and { }) outlined, checked and edited through the tools in process, its regions kept byte for byte; a region the rule cannot close is refused; a form compiled in a live image with its file's readtable"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "lisp-mcp" "0.35.0")
               (:version "lisp-source-protocol" "0.5.1")
               "mcp-protocol"
               "uiop")
  ;; the spawned image loads slynk and named-readtables with ASDF
  :properties (:cl-repo (:ci (:with ("slynk" "named-readtables"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
