(defsystem "harness-demos-lisp-mcp-inspect"
  :version "0.1.0"
  :description "Demo of lisp-mcp 0.20.0 inspector handles (lisp-mcp#109): two clients of one stdio server walk an image's one inspector at once and each sees only its own views; the same walk without handles mixes them; a forgotten handle is a tool error the client recovers from; debug-eval-in-frame gives Swank's value bare (repl-protocol#68)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "lisp-mcp" "0.20.0")
               (:version "repl-protocol" "0.12.2")
               "mcp-protocol" "mcp-backend-stdio" "bordeaux-threads" "alexandria")
  ;; repl-spawn images load swank with ASDF from where the server finds it
  :properties (:cl-repo (:ci (:with ("swank"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
