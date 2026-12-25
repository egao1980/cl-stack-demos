(defsystem "harness-demos-dns-system"
  :version "0.2.0"
  :description "Demo of dns-backend-system 0.2.0 (dns-protocol#2, dns-backend-system#3): the OS resolver behind dns-protocol's resolve; getaddrinfo for A/AAAA with TTL 0, res_nquery wire answers for other types, NXDOMAIN with use-value, a timeout with retry through the seam, the cache keeping nothing, native-status, threads; every record type, on ABCL through JNDI text or RDATA"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "dns-backend-system" "0.2.0")
               (:version "dns-protocol" "0.13.0")
               "ip-protocol"
               "concurrency-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
