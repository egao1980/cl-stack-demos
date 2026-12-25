(defsystem "harness-demos-private-dns"
  :version "0.3.0"
  :description "Demo of private DNS: dns-backend-doh 0.1.0 and dns-backend-dot 0.1.0 on dns-protocol 0.3.0 and http-backend-async 0.5.0 (dns-protocol#3) against loopback DoH (http-server-protocol router on Hunchentoot and the HTTP/2 backend, TLS from a demo CA made with crypto-protocol, a bearer-token route, mutual TLS per route and per listener) and DoT (io-socket tls-accept) servers for a fake zone: bootstrap address, token, SPKI pin, POST and GET, HTTP/1.1 and HTTP/2, 401 and mutual TLS refusals with restarts, wrong pin / name / CA, EDNS padding on the wire, DoT reuse and pipelining, failover, strict and opportunistic privacy, a plain-DNS listener that sees nothing in strict mode, dnspython DoH / DoT cross-checks"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "dns-protocol" "0.11.1")
               (:version "dns-backend-doh" "0.3.0")
               (:version "dns-backend-dot" "0.4.0")
               (:version "http-backend-async" "0.5.0")
               (:version "dns-backend-stub" "0.3.0")
               "http-protocol"
               (:version "http-server-protocol" "0.7.0")
               (:version "http-server-backend-hunchentoot" "0.6.0")
               (:version "http-server-backend-http2" "0.6.0")
               "io-socket" "io-socket/tls" "io-protocol"
               (:version "cl-stack-ssl" "3.5.9.10")
               (:version "crypto-protocol" "0.5.1")
               "crypto-backend-ironclad"
               "encoding-protocol"
               "ip-protocol"
               "process-protocol"
               "process-backend-uiop"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "pki")
               (:file "servers")
               (:file "python")
               (:file "demo")
               (:file "ddr")
               (:file "cache")))
