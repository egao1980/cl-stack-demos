(defsystem "harness-demos-wasm"
  :version "0.4.1"
  :description "Demo of wasm-protocol 0.4.1: WAT read and printed with comments kept, names beside indices, exact float bits, REPL input, .wast scripts, WAT-SYNTAX-ERROR with SKIP-FIELD and USE-VALUE, a module saved as .wasm and loaded back with names and comments (WASM-BINARY-ERROR, SKIP-SECTION), and validation: a module, a bare expression typed REPL-style, new fields and redefinitions read with READ-WAT-INPUT :REDEFINE (WASM-VALIDATION-ERROR, SKIP-FIELD)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "wasm-protocol" "0.4.1"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
