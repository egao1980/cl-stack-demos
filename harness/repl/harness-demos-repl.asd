(defsystem "harness-demos-repl"
  :version "0.1.0"
  :description "Demo of the non-Lisp repl-protocol 0.4.0 backends: one CLOS API over a Lisp image (Swank), Python, Node.js, a browser page, bash, zsh, sh and PowerShell; a capability matrix read from the live connections; fix-and-retry in Python, pause / live edit / restart-frame in Node.js, a headless Chrome page, a persistent shell session"
  :author "egao1980"
  :license "MIT"
  :depends-on ((:version "repl-protocol" "0.4.0")
               (:version "repl-backend-swank" "0.3.0")
               (:version "repl-backend-python" "0.1.0")
               "repl-backend-shell"
               "repl-backend-cdp"
               ;; repl-backend-powershell is optional: looked up at run time
               ;; (section 7), so the project loads without it.
               "process-protocol"
               "process-backend-uiop"
               "uiop")
  ;; repl-spawn images load swank with ASDF from where this image finds it:
  ;; an install root, not a dependency (as in harness/image).
  :properties (:cl-repo (:ci (:with ("swank"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "sessions")
               (:file "overview")
               (:file "python")
               (:file "javascript")
               (:file "shell")
               (:file "powershell")
               (:file "run")))
