(defsystem "harness-demos-ui-flutter"
  :version "0.2.0"
  :description "Demo of ui-wire 0.2.0's ui-wire/ws, the UI wire over a WebSocket that the Flutter shells dial: a gallery program behind MAKE-WIRE-LISTENER and views that WIRE-DIAL it, a listener that stops and a view that comes back with its outbox, who may dial (Origin, Host, 426, 404, :APP), WIRE-LISTENER-OPEN and WIRE-DIAL-ERROR with their restarts. And of ui-flutter 0.1.0, the Lisp side of those shells: golden sessions, ui-wire's player against the Dart view end, LAUNCH-SHELL with its token on standard input; SERVE-GALLERY serves a gallery program and starts the Flutter shell on it"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-wire" "0.2.0")
               "ui-wire/ws"
               "ui-wire/conformance"
               (:version "ui-flutter" "0.1.0")
               (:version "ui-protocol" "0.9.2")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "http-protocol"
               "http-backend-async"
               "event-backend-libuv"
               "encoding-protocol"
               "json-protocol"
               (:version "process-protocol" "0.17.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:static-file "shell" :pathname "../stand-in/shell.lisp")))
