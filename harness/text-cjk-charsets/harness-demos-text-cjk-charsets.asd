(defsystem "harness-demos-text-cjk-charsets"
  :version "0.1.0"
  :description "Demo of encoding-protocol 0.18.0 (#8): shift_jis, cp932, euc_jp, gb2312 and gbk as Python's codecs, octet for octet; mime-protocol 0.6.0 charset-superset for mail labels; ENCODING-TRANSCODE-ERROR and the LOAD-CHARSET-SYSTEM restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.18.0") (:version "mime-protocol" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
