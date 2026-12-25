(defsystem "harness-demos-cli-completion"
  :version "0.2.0"
  :description "Demo of cli-protocol 0.5.0: shell completion (an app with subcommands, a choice option and file arguments, EMIT-COMPLETION for bash and zsh, the bash script sourced in a real bash and macOS /bin/bash 3.2, zsh -n and compdef) and typed conditions (CLI-INVALID-CHOICE with a USE-VALUE restart, the USE-VALUE restart for an unknown shell, --help as a CLI-EXIT that an ERROR clause does not catch, an unknown :KIND and no backend)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cli-protocol" "0.5.0")
               (:version "cli-backend-clingon" "0.5.0")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
