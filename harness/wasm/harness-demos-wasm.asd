(defsystem "harness-demos-wasm"
  :version "0.2.0"
  :description "Demo of wasm-protocol 0.2.0: WAT read and printed with comments kept, names beside indices, exact float bits, REPL input, .wast scripts, WAT-SYNTAX-ERROR with SKIP-FIELD and USE-VALUE, and a module saved as .wasm and loaded back with names and comments (WASM-BINARY-ERROR, SKIP-SECTION)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "wasm-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
