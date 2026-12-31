(defsystem "harness-demos-http-server-media-type"
  :version "0.1.0"
  :description "Demo of the http-server-protocol 0.10.0 request media type check: REQUEST-MEDIA-TYPE-P over a table of Content-Type values and patterns, :REQUIRE-TYPE on REQUEST-BODY-TEXT signalling REQUEST-BODY-UNSUPPORTED-MEDIA-TYPE (415) before the body is read, its readers and CONTINUE restart, and the 415 over real loopback HTTP from a plain Clack app, rpc-backend-http 0.3.1 and mcp-backend-streamable-http 0.6.0 (Hunchentoot server, http-backend-async client on libuv)."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-server-protocol" "0.10.0")
               "http-server-backend-hunchentoot"
               (:version "rpc-backend-http" "0.3.1")
               (:version "mcp-backend-streamable-http" "0.6.0")
               "mcp-protocol"
               "rpc-protocol"
               "http-protocol"
               "http-backend-async"
               "event-backend-libuv"
               "process-backend-uiop"
               "encoding-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
