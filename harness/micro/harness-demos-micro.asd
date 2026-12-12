(defsystem "harness-demos-micro"
  :version "0.2.0"
  :description "cl-stack-micro with a scripted model. 0.5.0 output bounds and look-ups: a big value cut at *value-cap*, the cap raised for one look, printed output cut to head and tail for the model and per form on the screen, a look-up kept off the screen, a cap with a bad shape put back, eval-in-frame of a circular list. 0.6.0 restart values: USE-VALUE picked by number with the value in the next reply, with and without an :interactive reader, a restart's own prompt answered by the model, an error in the value form, an empty reply that leaves the restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-micro" "0.6.0")
               (:version "repl-protocol" "0.9.0"))
  ;; the spawned image loads slynk with ASDF from where this image finds it
  :properties (:cl-repo (:ci (:with ("slynk"))))
  :pathname "src"
  :serial t
  :components ((:file "bounds")
               (:file "restarts")))
