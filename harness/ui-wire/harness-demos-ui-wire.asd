(defsystem "harness-demos-ui-wire"
  :version "0.1.0"
  :description "Demo of ui-wire 0.1.0 (slice UW, wire version 1.0) on the headless backend: a run and a view that share only a channel of JSON texts, an event answered at most once across a broken link and then ACKED, a gap in FROM closed by a resync, an offline view replaying its outbox with a STALE refusal, three published conformance scripts and a hand-written JSON Lines peer over MAKE-STREAM-CHANNEL, and WIRE-REFUSED with its USE-VALUE and CONTINUE restarts"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-wire" "0.15.0")
               "ui-wire/conformance"
               "ui-wire/ws"
               (:version "ui-protocol" "0.14.0")
               (:version "ui-layout" "0.7.0")
               "ui-layout/gallery"
               "ui-protocol/headless")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
