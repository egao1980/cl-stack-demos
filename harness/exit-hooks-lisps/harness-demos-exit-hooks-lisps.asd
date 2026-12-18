(defsystem "harness-demos-exit-hooks-lisps"
  :version "0.2.0"
  :description "Demo of process-protocol exit hooks and the portable user-interrupt (Ctrl-C) condition on SBCL, ECL, CCL, ABCL and Miser (process-protocol#23, #34): hooks run once at exit, newest first, a failing hook is one line and the exit code stays; a bad designator fixed with the store-value restart; SIGINT caught as user-interrupt and resumed with continue (Miser: caught, no continue)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.11.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
