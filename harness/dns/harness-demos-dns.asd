(defsystem "harness-demos-dns"
  :version "0.4.0"
  :description "Demo of dns-protocol 0.2.0 and dns-backend-stub 0.1.1 (cl-stack#588) against a loopback authoritative server written with dns-protocol's codec: every record type, CNAME chains, resolve-addresses, reverse-lookup, NXDOMAIN and no-answer with USE-VALUE and RETRY, truncation and the TCP fallback, dropped queries (timeout, attempts, lifetime) and failover, SERVFAIL and REFUSED servers, EDNS rejection, the search list and ndots, spoofed and garbage replies, rotate; wire octets and dnspython decoding them, dnspython resolving through the same server"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "dns-protocol" "0.14.0")
               (:version "dns-backend-stub" "0.1.1")
               (:version "dns-backend-dot" "0.4.0")
               "io-socket/tls"
               "crypto-protocol"
               "crypto-backend-ironclad"
               "policy-protocol"
               "io-socket"
               "io-protocol"
               "process-protocol"
               "process-backend-uiop"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "server")
               (:file "python")
               (:file "demo")
               (:file "v05")
               (:file "v07")
               (:file "v08")
               (:file "v10")
               (:file "v11")
               (:file "v11-dot")
               (:file "v12")
               (:file "v13")
               (:file "v14")))
