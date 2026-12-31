(defsystem "harness-demos-a2a-callers"
  :version "0.2.0"
  :description "Demo of per-caller A2A tasks: rpc-protocol 0.3.0 *RPC-PRINCIPAL* bound by rpc-backend-http 0.3.0 from :AUTHENTICATE (a bearer token looked up to a name), a2a-protocol 0.5.0 SERVE-A2A scoping tasks by it, a2a-backend-jsonrpc 0.3.0 MAKE-A2A-APP :AUTHENTICATE, and the same over gRPC (a2a-backend-grpc 0.3.0 on rpc-protocol-grpc 0.3.0 :AUTHENTICATE, token as call metadata); alice and bob each see only their own tasks, bob's GetTask / CancelTask of alice's task is task-not-found (a USE-VALUE restart supplies a stand-in), an unauthenticated or wrong-token caller sees only anonymous tasks, the extended card is refused without a principal, and two client threads at once never see each other's tasks"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "a2a-protocol" "0.5.0")
               (:version "rpc-protocol" "0.3.0")
               (:version "rpc-backend-http" "0.3.0")
               (:version "a2a-backend-jsonrpc" "0.3.0")
               (:version "a2a-backend-grpc" "0.3.0")
               (:version "rpc-protocol-grpc" "0.3.0")
               (:version "grpc-protocol" "0.3.0")
               (:version "grpc-backend-http2" "0.6.0")
               "http-backend-async/http2"
               "http2/server/threaded"
               "http-server-protocol"
               "http-server-backend-hunchentoot"
               "http-protocol"
               (:version "http-backend-async" "0.9.0")
               "event-backend-libuv"
               "process-backend-uiop"
               "concurrency-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
