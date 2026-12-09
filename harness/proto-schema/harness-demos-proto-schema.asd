(defsystem "harness-demos-proto-schema"
  :version "0.1.0"
  :description "Demo of schema-protocol-proto 0.3.0 on schema-protocol 0.3.1: a proto3 file (nested message, enum, oneof, map, packed repeated field, google.protobuf.Timestamp, reserved ranges, a service) parsed with PARSE-SCHEMA :FORMAT :PROTO, the classes and their :PROTO slot and class annotations, FIND-PROTO-FILE, PROTO-ENUM-INFO, an instance built with PARSE from a hash table and dumped back, EMIT-PROTO and an emit -> parse round trip, and a PROTO-SCHEMA-ERROR with line and column"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "schema-protocol" "0.3.1")
               (:version "schema-protocol-proto" "0.3.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
