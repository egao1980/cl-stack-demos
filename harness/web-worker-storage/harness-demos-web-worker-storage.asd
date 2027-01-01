(defsystem "harness-demos-web-worker-storage"
  :version "0.2.0"
  :description "Demo of web-worker-storage 0.1.1 and cl-stack-web-worker 0.4.2 (cl-stack#1480): a notes application whose Lisp image runs in a web worker and keeps the notes in a file that is still there after a reload"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-web-worker" "0.4.2")
               (:version "web-worker-storage" "0.1.1")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "cl-stack-pathlib" "0.30.1")
               ;; For the browser's world: the facade depends on it on Miser only, and
               ;; cl-repo resolves for the Lisp that runs it (cl-repository#657).
               (:version "js-bridge-backend-miser" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "notes")))
