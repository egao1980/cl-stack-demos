(defsystem "harness-demos-response-limits"
  :version "0.1.0"
  :description "Demo of http-protocol 0.8.0's response size limits on both HTTP client backends (http-backend-dexador 0.3.0, http-backend-async 0.7.0): an endless head, a 50 MB Content-Length refused before it is allocated, a 289-octet gzip body that inflates to 256 KiB, stacked codings, the specials as defaults, and :want-stream, all against loopback origins, each refused with http-response-too-large"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-protocol" "0.8.0")
               (:version "http-backend-dexador" "0.3.0")
               (:version "http-backend-async" "0.7.0")
               "event-backend-libuv"
               "process-backend-uiop"
               "http-encoding-chipz"
               "usocket" "bordeaux-threads" "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
