(defsystem "harness-demos-zip-interop"
  :version "0.4.0"
  :description "Demo of compression-protocol 0.10.0's zip writer: one set of entries written stored and deflated (sizes before and after, a per-entry :method override, a DOS date with its odd second rounded down), read back with CRC-32 checks, then opened by CPython zipfile through uv: testzip() passes, ZIP_DEFLATED / ZIP_STORED, date_time, CRC and sizes as written"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "compression-protocol" "0.16.0")
               (:version "compression-backend-chipz" "0.7.0")
               (:version "json-protocol" "0.3.0")
               "json-backend-jzon"
               (:version "process-protocol" "0.4.2")
               "process-backend-uiop"
               (:version "encoding-protocol" "0.3.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
