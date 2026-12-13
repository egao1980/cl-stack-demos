(defsystem "harness-demos-tui-controls"
  :version "0.1.0"
  :description "Demo of tui-protocol 0.4.0's control-character handling: a hostile string (tab, SGR, CR, BS, NEL, DEL, CSI, BEL) drawn, rendered and fed to a terminal emulator, before and after; tab stops; the tui-protocol#4 repro; the policy that decides"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "tui-protocol" "0.4.0")
               "terminal-protocol" "terminal-backend-lisp" "policy-protocol"
               "encoding-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
