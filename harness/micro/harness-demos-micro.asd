(defsystem "harness-demos-micro"
  :version "0.1.0"
  :description "cl-stack-micro 0.5.0 output bounds and look-ups, with a scripted model: a big value cut at *value-cap*, the cap raised for one look, printed output cut to head and tail for the model and per form on the screen, a look-up kept off the screen, a cap with a bad shape put back, eval-in-frame of a circular list"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-micro" "0.5.0"))
  ;; the spawned image loads slynk with ASDF from where this image finds it
  :properties (:cl-repo (:ci (:with ("slynk"))))
  :pathname "src"
  :components ((:file "bounds")))
