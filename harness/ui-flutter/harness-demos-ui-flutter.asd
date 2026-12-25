(defsystem "harness-demos-ui-flutter"
  :version "0.1.0"
  :description "Demo of ui-wire 0.2.0's ui-wire/ws, the UI wire over a WebSocket that the Flutter shells dial: a gallery program behind MAKE-WIRE-LISTENER and views that WIRE-DIAL it, a listener that stops and a view that comes back with its outbox, who may dial (Origin, Host, 426, 404, :APP), WIRE-LISTENER-OPEN and WIRE-DIAL-ERROR with their restarts, and SERVE-GALLERY, a listener for the Flutter shell"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-wire" "0.2.0")
               "ui-wire/ws"
               (:version "ui-protocol" "0.9.0")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "http-protocol"
               "http-backend-async"
               "event-backend-libuv"
               "encoding-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
