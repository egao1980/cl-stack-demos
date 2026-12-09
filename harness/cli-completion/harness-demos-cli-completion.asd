(defsystem "harness-demos-cli-completion"
  :version "0.1.0"
  :description "Demo of cli-protocol 0.3.0 shell completion: an app with subcommands, a choice option and file arguments, EMIT-COMPLETION for bash and zsh, the bash script sourced in a real bash (and macOS /bin/bash 3.2) with COMPREPLY shown for subcommands, options, choices and files, the zsh script checked with zsh -n and compdef, the choice option enforced by PARSE, and the USE-VALUE restart for an unknown shell"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cli-protocol" "0.3.0")
               (:version "cli-backend-clingon" "0.3.0")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
