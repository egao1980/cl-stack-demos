(defsystem "harness-demos-cli-completion/notes"
  :description "The notes app with dynamic completion, loaded alone by the bin/notes wrapper"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cli-protocol" "0.9.0")
               (:version "cli-backend-clingon" "0.6.0"))
  :pathname "src"
  :components ((:file "notes")))

(defsystem "harness-demos-cli-completion"
  :version "0.5.0"
  :description "Demo of cli-protocol 0.9.0: shell completion. Static scripts (an app with subcommands, a choice option and file arguments, EMIT-COMPLETION for bash and zsh, sourced in a real bash and macOS /bin/bash 3.2, zsh -n and compdef), typed conditions (CLI-INVALID-CHOICE with USE-VALUE, unknown shell, --help as a CLI-EXIT, unknown :KIND, no backend), dynamic completion: COMPLETE-WORDS with callbacks reading the current directory, CLI-COMPLETION-ERROR with its CONTINUE restart, a real bash calling the program back on each TAB, and a shell defined outside cli-protocol on the exported completion model, and the matched subcommand as a value of PARSE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cli-protocol" "0.9.0")
               (:version "cli-backend-clingon" "0.6.0")
               (:version "process-protocol" "0.16.0")
               (:version "process-backend-uiop" "0.3.5")
               "harness-demos-cli-completion/notes")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
