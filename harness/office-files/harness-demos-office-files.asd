(defsystem "harness-demos-office-files"
  :version "0.1.0"
  :description "Demo of doc-extract-render-ooxml 0.3.0: one extracted-document built in code rendered to XLSX and DOCX, their sizes, the same SHA-256 on two runs, openpyxl reading the typed cells and column widths and python-docx reading heading and list styles (uv), and PARSE-DOCUMENT reading both files back"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "doc-extract-render-ooxml" "0.3.0")
               (:version "doc-extract-render" "0.1.2")
               (:version "doc-extract-protocol" "0.5.2")
               (:version "crypto-protocol" "0.8.0")
               (:version "crypto-backend-ironclad" "0.4.0")
               (:version "encoding-protocol" "0.9.0")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
