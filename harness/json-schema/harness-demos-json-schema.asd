(defsystem "harness-demos-json-schema"
  :version "0.1.0"
  :description "Demo of schema-protocol-json 0.5.0, full JSON Schema (drafts 2020-12 to draft-04): an order API in 2020-12 ($defs, $ref, $dynamicRef recursion, unevaluatedProperties, if/then/else, dependentSchemas, prefixItems, contains/minContains) validated by one compiled validator; flag, basic and detailed output with instance and schema locations; the same schemas under draft-04, draft-07, 2019-09 and 2020-12; format as annotation or assertion through /formats; remote $ref through /http against a loopback http-server-protocol server (offline default, REGISTER-SCHEMA and USE-VALUE restarts, allow-list, 404, size cap, cache); a schema-class compiled from a schema and emitted back; conditions for bad schemas; the vendored JSON-Schema-Test-Suite per draft; a cross-check against ajv, @hyperjump/json-schema and python-jsonschema with a reason for each difference; a compile-once benchmark"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "schema-protocol-json" "0.5.0")
               "schema-protocol-json/formats"
               "schema-protocol-json/http"
               (:version "schema-protocol" "0.2.4")
               "json-protocol"
               (:version "json-backend-jzon" "0.3.1")
               (:version "http-protocol" "0.5.2")
               (:version "http-backend-async" "0.4.0")
               (:version "event-backend-libuv" "0.2.8")
               (:version "http-server-protocol" "0.6.0")
               (:version "http-server-backend-hunchentoot" "0.4.0")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5")
               "closer-mop"
               "cl-ppcre"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "util")
               (:file "server")
               (:file "demo")
               (:file "report")))
