(defsystem "harness-demos-git-remotes"
  :version "0.1.0"
  :description "Demo of revision-backend-git 0.6.0 remotes: clone-repository (progress, bare, depth), fetch-remote (fast-forward, new, prune), push-remote (remote-update values), push-rejected with the permit-force-gated force restart retried under --force-with-lease"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "revision-backend-git" "0.6.0")
               (:version "revision-protocol" "0.4.0")
               (:version "process-protocol" "0.3.0")
               (:version "process-backend-uiop" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
