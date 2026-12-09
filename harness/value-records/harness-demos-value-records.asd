(defsystem "harness-demos-value-records"
  :version "0.1.0"
  :description "Demo of value-protocol 0.2.2: immutable value records (structural equality, hashing, updated copies, SETF on a place), interning, flat value vectors with fused field access, and a one-million-note score transposed as a vector of records and as a flat vector, with allocation and GC figures"
  :author "egao1980"
  :license "MIT"
  :depends-on ((:version "value-protocol" "0.2.2")
               "trivial-garbage")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
