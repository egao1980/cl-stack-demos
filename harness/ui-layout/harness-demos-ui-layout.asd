(defsystem "harness-demos-ui-layout"
  :version "0.2.0"
  :description "Demo of ui-layout 0.4.0: layout constraints as data and the optimize-protocol problem they become, exact rectangles on Cassowary while a window narrows, content sizes, an impossible layout with its report and restarts, a session with a resize and a drag, squared wishes on the exact QP backend and on OSQP with the acceptance verdict, the constrained container in a headless ui-protocol run, the gallery's programs by their shared names, and a tree whose window is dragged without a new solve"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-layout" "0.4.0")
               (:version "ui-layout/headless" "0.1.0")
               (:version "ui-layout/gallery" "0.3.0")
               (:version "ui-protocol" "0.8.0")
               "ui-protocol/headless"
               (:version "optimize-protocol" "0.13.0")
               (:version "optimize-protocol/acceptance" "0.13.0")
               (:version "optimize-backend-cassowary" "0.2.0")
               (:version "optimize-backend-qp" "0.1.0")
               (:version "optimize-backend-osqp" "0.1.0")
               (:version "log-protocol" "0.1.4"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
