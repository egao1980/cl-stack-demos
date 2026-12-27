(defsystem "harness-demos-ip-global"
  :version "0.1.0"
  :description "A request forgery guard on ip-protocol's IP-GLOBAL-P: IPv6 forms that hide a private IPv4 address"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ip-protocol" "0.4.0"))
  :pathname "src"
  :components ((:file "demo")))
