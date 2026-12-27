(defsystem "harness-demos-ui-layout"
  :version "0.5.0"
  :description "Demo of ui-layout 0.7.1: layout constraints as data and the optimize-protocol problem they become, exact rectangles on Cassowary while a window narrows, content sizes, an impossible layout with its report and restarts, a session with a resize and a drag, squared wishes on the exact QP backend and on OSQP with the acceptance verdict, the constrained container in a headless ui-protocol run, the gallery's programs by their shared names, a tree whose window is dragged without a new solve, a mail program whose panes are arranged by rules an agent reads and changes, and two views of one run behind ui-wire, each told its own rectangles by the message of wire 1.3"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-layout" "0.7.1")
               (:version "ui-layout/headless" "0.1.0")
               (:version "ui-layout/gallery" "0.3.0")
               (:version "ui-protocol" "0.10.0")
               "ui-protocol/headless"
               (:version "optimize-protocol" "0.13.0")
               (:version "optimize-protocol/acceptance" "0.13.0")
               (:version "optimize-backend-cassowary" "0.2.0")
               (:version "optimize-backend-qp" "0.1.0")
               (:version "optimize-backend-osqp" "0.1.0")
               (:version "log-protocol" "0.1.4")
               (:version "ui-wire" "0.13.0")
               (:version "json-protocol" "0.17.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "rules")
               (:file "views")
               (:file "main")))

(defsystem "harness-demos-ui-layout/film"
  :description "The pictures of rules.mp4: the mail program of harness-demos-ui-layout while its window changes, drawn as SVG and taken by a headless browser"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-ui-layout"
               (:version "canvas-protocol" "0.17.0")
               (:version "json-protocol" "0.15.0")
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch")
  :pathname "src"
  :components ((:file "film")))

(defsystem "harness-demos-ui-layout/film-views"
  :description "The pictures of views.mp4: two views of one run behind a wire while their windows change, drawn as SVG and taken by a headless browser"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-ui-layout"
               (:version "canvas-protocol" "0.17.0")
               (:version "json-protocol" "0.17.0")
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch")
  :pathname "src"
  :components ((:file "film-views")))

(defsystem "harness-demos-ui-layout/measure"
  :description "What one resize costs over ui-wire: from a new width to its rectangles at the view, over a WebSocket on loopback, with a time added to each round trip"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-ui-layout"
               "ui-wire/ws"
               "bordeaux-threads")
  :pathname "src"
  :components ((:file "measure")))
