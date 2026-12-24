(defsystem "harness-demos-dns-system"
  :version "0.1.0"
  :description "Demo of dns-backend-system 0.1.0 (dns-protocol#2): the OS resolver behind dns-protocol's resolve; getaddrinfo for A/AAAA with TTL 0, res_nquery wire answers for other types, NXDOMAIN with use-value, a timeout with retry through the seam, the cache keeping nothing, native-status, threads"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "dns-backend-system" "0.1.0")
               (:version "dns-protocol" "0.8.1")
               "ip-protocol"
               "concurrency-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
