(defsystem "harness-demos-repl"
  :version "0.2.0"
  :description "Demo of the non-Lisp repl-protocol 0.4.1 backends: one CLOS API over a Lisp image (Swank), Python, Node.js, a browser page, bash, zsh, sh and PowerShell; a capability matrix read from the live connections; fix-and-retry in Python, pause / live edit / restart-frame in Node.js, a headless Chrome page, a persistent shell session"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "repl-protocol" "0.18.0")
               (:version "repl-backend-swank" "0.5.0")
               (:version "repl-backend-python" "0.5.0")
               (:version "repl-backend-shell" "0.2.0")
               (:version "repl-backend-cdp" "0.4.0")
               ;; section 7 is skipped when pwsh is not on PATH
               (:version "repl-backend-powershell" "0.4.0")
               "bordeaux-threads"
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
               (:file "images")
               (:file "requests")
               (:file "save")
               (:file "run")))
