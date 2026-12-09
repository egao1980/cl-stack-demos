(defsystem "harness-demos-cl-repo-init-bundle"
  :version "0.1.0"
  :description "Demo of cl-repo client 0.29.0 / 0.30.x: `cl-repo init` (cl-repository#322) for the library, protocol and app templates, each passing `cl-repo test` as created, init into an existing directory and a refused clash; `cl-repo bundle` (#321) on the app template and on an app with a native library, run from a clean directory with the store hidden, exit codes, the native library loading from the bundle's lib/; a cl-stack-ssl app bundled and run with the store hidden (0.30.1); against `uv init` and PyInstaller"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "util")
               (:file "init")
               (:file "bundle")
               (:file "compare")))
