(defsystem "harness-demos-ui-flutter"
  :version "0.6.0"
  :description "Demo of ui-wire's ui-wire/ws, the UI wire over a WebSocket that the Flutter shells dial: a gallery program behind MAKE-WIRE-LISTENER and views that WIRE-DIAL it, a listener that stops and a view that comes back with its outbox, who may dial (Origin, Host, 426, 404, :APP), WIRE-LISTENER-OPEN, WIRE-LISTENER-CLEARTEXT (0.4.0) and WIRE-DIAL-ERROR with their restarts; its credentials and pairing codes. And of ui-flutter 0.5.0, the Lisp side of those shells: golden sessions, ui-wire's player against the Dart view end, BUILT-SHELL-PATHNAME, LAUNCH-SHELL with its token on standard input, SERVE-SHELL with the page in a headless browser, which pairs with a typed code and with a link that waits for Connect; SERVE-GALLERY serves a gallery program to the Flutter shell and to its page, FILM-WEB-SHELL and FILM-PAIRING show the page in a window for the recordings"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-wire" "0.4.0")
               "ui-wire/ws"
               "ui-wire/conformance"
               (:version "ui-flutter" "0.5.0")
               (:version "ui-protocol" "0.9.2")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "http-protocol"
               "http-backend-async"
               "event-backend-libuv"
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "encoding-protocol"
               "json-protocol"
               (:version "process-protocol" "0.17.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "film")
               (:static-file "shell" :pathname "../stand-in/shell.lisp")))
