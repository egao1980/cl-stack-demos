(defsystem "harness-demos-command-lines"
  :version "0.1.0"
  :description "Demo of command strings to argv: process-protocol 0.12.0 parse-command-line / command-line-words (:posix and :windows grammars, spans, syntax errors) and cl-stack-pathlib 0.17.0 resolve-command-line (the CreateProcess search for an unquoted program path with spaces), ending in a real run of a program whose path holds a space (process-protocol#37, cl-stack-pathlib#103, lisp-mcp#129)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.12.0")
               (:version "process-backend-uiop" "0.3.7")
               (:version "cl-stack-pathlib" "0.17.0")
               "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
