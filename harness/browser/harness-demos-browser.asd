(defsystem "harness-demos-browser"
  :version "0.3.0"
  :description "Demo of browser-protocol 0.5.0 on a real headless Chrome: launch, navigate that waits, CDP replies by id and events, screenshots, print-pdf (read back with doc-extract-backend-pdf), page tests (wait-for, with-page-log, click-element, type-text), computer-use-loop with a scripted model, a browser that goes away, connect-cdp and close-browser"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "browser-protocol" "0.5.0") "browser-protocol/launch"
               (:version "doc-extract-backend-pdf" "0.3.0")
               (:version "doc-extract-protocol" "0.5.1")
               "image-protocol" "llm-protocol" "log-protocol" "encoding-protocol"
               "process-protocol" "json-protocol" "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
