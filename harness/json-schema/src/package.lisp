(defpackage #:harness-demos-json-schema
  (:use #:cl)
  (:local-nicknames (#:js #:schema-protocol-json)
                    (#:sch #:schema-protocol)
                    (#:json #:json-protocol)
                    (#:hp #:http-protocol)
                    (#:srv #:http-server-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
