(defsystem "harness-demos-ui-miser"
  :version "0.1.0"
  :description "One small ui-protocol program (a chart, a text that changes, a button) on the Miser Lisp and on SBCL: headless, as a page of ui-backend-webview and in a window of ui-backend-impeller, at the sizes of a phone and of a tablet"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.27.1")
               "ui-protocol/headless"
               (:version "canvas-protocol" "0.20.0"))
  :serial t
  :pathname "src"
  :components ((:file "package") (:file "energy")))

(defsystem "harness-demos-ui-miser/web"
  :description "The program as a page, used in a headless browser"
  :depends-on ("harness-demos-ui-miser"
               (:version "ui-backend-webview" "0.9.0")
               (:version "canvas-backend-svg" "0.6.0") ; draws the page's charts
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "bordeaux-threads")
  :pathname "src"
  :components ((:file "web")))

(defsystem "harness-demos-ui-miser/window"
  :description "The program in a hidden window that Impeller draws"
  :depends-on ("harness-demos-ui-miser"
               (:version "ui-backend-impeller" "0.3.0")
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-lisp" "0.1.0"))
  :pathname "src"
  :components ((:file "window")))
