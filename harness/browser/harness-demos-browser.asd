(defsystem "harness-demos-browser"
  :version "0.2.0"
  :description "Demo of browser-protocol 0.4.0 on a real headless Chrome: launch with LAUNCH-BROWSER / WITH-BROWSER, NAVIGATE that waits for the load event (:wait-until, :timeout), CDP replies matched by id while events arrive, ON-CDP-EVENT / WAIT-FOR-CDP-EVENT, SCREENSHOT of the viewport, :full-page and :selector, PRINT-PDF with :page-size, :margins, :landscape, :prefer-css-page-size and :print-background (paper read back with doc-extract-backend-pdf, PDFs saved to output/), Chrome's JSON through json-protocol, a failed navigation as BROWSER-ERROR, CONNECT-CDP to a running browser, and CLOSE-BROWSER stopping the process and removing the profile"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "browser-protocol" "0.4.0") "browser-protocol/launch"
               (:version "doc-extract-backend-pdf" "0.3.0")
               (:version "doc-extract-protocol" "0.5.1")
               "image-protocol" "encoding-protocol"
               "process-protocol" "json-protocol" "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
