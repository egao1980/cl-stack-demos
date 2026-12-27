(defsystem "harness-demos-ui-webview"
  :version "0.1.0"
  :description "Demo of ui-backend-webview 0.1.0 (slice U1): the ui-protocol gallery in real windows (:helper and :in-process), driven by its agent scripts, with a screenshot through UI-CAPTURE and the missing-runtime path through USE-BROWSER"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.3.0")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               (:version "ui-backend-webview" "0.1.0")
               "ui-backend-webview/window"
               (:version "cl-stack-webview" "0.12.0.1")
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-lisp" "0.1.0")
               (:version "log-protocol" "0.1.4")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))

(defsystem "harness-demos-ui-webview/page"
  :description "Demo of ui-backend-webview 0.7.0: a mail program in the page, used with mouse, keys and drag and drop in a headless browser; writes the pictures of page.mp4"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-webview" "0.7.0")
               (:version "ui-protocol" "0.23.0")
               "logic-protocol"
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "bordeaux-threads")
  :pathname "src"
  :components ((:file "page")))
