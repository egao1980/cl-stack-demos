(defsystem "harness-demos-lisp-mcp-read-roots"
  :version "0.1.0"
  :description "Demo of lisp-mcp 0.30.0 (egao1980/lisp-mcp#172): read-only roots. source-outline, source-read and source-check read a published system's source outside the project; edit refuses it and the file is unchanged; source-find-definitions does not scan it; without --read-root the same read is refused"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "lisp-mcp" "0.30.0")
               "lisp-source-protocol"
               "mcp-protocol"
               "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
