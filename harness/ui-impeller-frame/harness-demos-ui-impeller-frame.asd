(defsystem "harness-demos-ui-impeller-frame"
  :version "0.1.0"
  :description "Demo of cl-stack-sdl3 3.4.22.0 and cl-stack-impeller 1.4.0.0 (slice UI1 of the self-drawn Impeller backend, cl-stack#1201): a paragraph laid out with no window, one frame drawn on the driver's OpenGL ES profile in a hidden SDL window, read back and saved as a PNG, presented, released in order; the event loop woken from a second thread"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-sdl3" "3.4.22.0")
               (:version "cl-stack-impeller" "1.4.0.0")
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-lisp" "0.1.0")
               "cffi"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "record")))
