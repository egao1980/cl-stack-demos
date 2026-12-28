(defsystem "harness-demos-ui-flutter"
  :version "0.10.0"
  :description "Demo of ui-wire's ui-wire/ws, the UI wire over a WebSocket that the Flutter shells dial, and of ui-flutter, the Lisp side of those shells: views that dial a run, come back and are refused, credentials and pairing codes, ui-wire's player against the Dart view end, launching the desktop shell, and the web shell in a headless browser, with declared pictures, a class of the program's own, drags with the mouse and with the keyboard, and a constrained container the run lays out"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-wire" "0.13.0")
               "ui-wire/ws"
               "ui-wire/conformance"
               "ui-wire/sessions"
               (:version "ui-flutter" "0.12.1")
               (:version "ui-layout" "0.7.0")
               (:version "ui-protocol" "0.29.0")
               "ui-protocol/commands"
               "command-protocol"
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "logic-protocol"
               "http-protocol"
               "http-backend-async"
               "event-backend-libuv"
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "encoding-protocol"
               "json-protocol"
               (:version "process-protocol" "0.19.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "film")
               (:file "shelf")
               (:file "keys")
               (:file "layout")
               (:file "approval")
               (:static-file "shell" :pathname "../stand-in/shell.lisp")))
