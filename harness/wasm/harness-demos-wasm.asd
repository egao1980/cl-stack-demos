(defsystem "harness-demos-wasm"
  :version "0.1.0"
  :description "Demo of wasm-protocol 0.1.0: WAT read and printed with comments kept, names beside indices, exact float bits, REPL input, .wast scripts, and WAT-SYNTAX-ERROR with the SKIP-FIELD and USE-VALUE restarts"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "wasm-protocol" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
