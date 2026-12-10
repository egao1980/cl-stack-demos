(defsystem "harness-demos-python-data-report"
  :version "0.1.0"
  :description "Data analysis pipeline on python-backend-cffi 0.3.0: real datasets (NYC TLC taxi trips, Palmer Penguins, the scipy MIT-BIH ECG) in DuckDB, Arrow columns over DuckDB's buffers (cl-stack-duckdb/arrow, :storage :foreign), handed to numpy with no copy, scipy statistics and signal processing, results cross-checked against DuckDB SQL, charts drawn by canvas-backend-svg and an A4 PDF report printed by headless Chrome (browser-protocol print-pdf), checked and rendered back with doc-extract-backend-pdf"
  :author "Nikolai Matiushev"
  :license "MIT"
  :defsystem-depends-on ((:version "asdf-python" "0.4.2")
                        (:version "python-backend-cffi" "0.3.0"))
  :depends-on ((:version "python-backend-cffi" "0.3.0")
               (:version "buffer-protocol" "0.2.0")
               (:version "cl-stack-duckdb" "2.0.1.6")
               "cl-stack-duckdb/arrow"
               (:version "arrow-protocol" "0.5.1")
               (:version "http-protocol" "0.5.3")
               (:version "http-backend-async" "0.5.2")
               (:version "event-protocol" "0.7.0")
               (:version "event-backend-libuv" "0.2.8")
               (:version "crypto-protocol" "0.10.0")
               (:version "encoding-protocol" "0.9.0")
               (:version "html-protocol" "0.1.3")
               (:version "canvas-protocol" "0.5.0")
               (:version "canvas-backend-svg" "0.1.0")
               (:version "browser-protocol" "0.4.0")
               "browser-protocol/launch"
               (:version "doc-extract-protocol" "0.5.2")
               (:version "doc-extract-backend-pdf" "0.3.0")
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-stb" "0.3.1")
               "cffi")
  :pathname "src"
  :components ((:python-requirements "python" :packages ("numpy" "scipy" "pooch")
                                     :python-version "3.14"
                                     :venv "harness-demos-python-data-report")
               (:cffi-python "python-cffi")
               (:file "package")
               (:file "support" :depends-on ("package"))
               (:file "data" :depends-on ("support"))
               (:file "analysis" :depends-on ("support" "python-cffi"))
               (:file "report" :depends-on ("support"))
               (:file "demo" :depends-on ("data" "analysis" "report"))))
