(defsystem "harness-demos-text-non-bmp"
  :version "0.1.0"
  :description "Demo of encoding-protocol 0.12.0: code points past U+FFFF through UTF-8/16/32, GB18030, the UTF-8 decoders and HTML references, the same octets on SBCL, CCL, ECL and ABCL (a surrogate pair there); CODE-POINT-STRING, STRING-CODE-POINTS; ENCODING-TRANSCODE-ERROR and the USE-VALUE restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.12.0") "encoding-protocol/cjk")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
