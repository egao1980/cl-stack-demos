(defsystem "harness-demos-wasm"
  :version "0.26.0"
  :description "Demo of wasm-protocol 0.6.0, wasm-backend-lisp 0.3.0 and repl-backend-wasm 0.1.0: WAT read and printed with comments kept, names beside indices, exact float bits, REPL input, .wast scripts, WAT-SYNTAX-ERROR with SKIP-FIELD and USE-VALUE, a module saved as .wasm and loaded back (WASM-BINARY-ERROR, SKIP-SECTION), validation (WASM-VALIDATION-ERROR, SKIP-FIELD), running modules on the Lisp interpreter: host imports, state, traps as conditions, WASM-HOST-ERROR and WASM-LINK-ERROR with USE-VALUE, depth and fuel, the spec suite; the debugger: fix and continue (backtrace, locals, EVAL-IN-FRAME, REDEFINE-FIELDS, RESTART-FRAME), RETRY-INSTRUCTION, stepping, INTERRUPT-CALL from another thread; a repl-protocol session in annotated WAT; a live session saved as a standard .wasm (SNAPSHOT-INSTANCE, WASM-CALL-RUNNING, WASM-SNAPSHOT-VALUE-ERROR with USE-NULL) that runs under Node and Wasmtime; and WebAssembly 3.0 (wasm-protocol 0.14.0, wasm-backend-lisp 0.9.0): multi-memory, memory64, tail calls, typed function references, exceptions, SIMD and relaxed SIMD, GC (rec groups, subtypes, packed fields, arrays, i31, casts, GC objects from Lisp, canonical type identity across modules), the wg-3.0 spec files"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "wasm-protocol" "0.23.0")
               "wasm-protocol/conformance"
               (:version "wasm-backend-lisp" "0.23.0")
               "concurrency-protocol"
               (:version "repl-protocol" "0.14.1")
               (:version "repl-backend-wasm" "0.5.0")
               "telemetry-protocol"
               "process-protocol"
               "process-backend-uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "engine")
               (:file "debug")
               (:file "repl")
               (:file "snapshot")
               (:file "wasm3")
               (:file "wasm3b")
               (:file "wasm3c")
               (:file "wasm3d")
               (:file "repl3")
               (:file "wasm3e")
               (:file "forms")
               (:file "source")))
