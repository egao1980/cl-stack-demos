(defsystem "harness-demos-ui-vocabulary"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.8.0 (slice UN) on the headless backend and of canvas-protocol 0.9.0: the wider vocabulary as an agent tree and mount ops with the extension tail, one selection model with UI-SELECTION-RULES, view-owned state with UI-NODE-STATE and NODE-OWNED-PROPS across a re-parent and a restoration, an agent on a tree and a listbox, a refused drop with UI-REFUSAL-TEXT, and the new canvas components rendered to HTML with a CANVAS-ERROR caught"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.23.0")
               "ui-protocol/headless"
               (:version "canvas-protocol" "0.9.0")
               "log-protocol"
               "logic-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
