(defsystem "harness-demos-ui-impeller-canvas"
  :version "0.1.0"
  :description "Demo of canvas-backend-impeller 0.1.0 (slice UI2 of the self-drawn Impeller backend, cl-stack#1237): canvas-protocol draw lists drawn with Impeller in a hidden window and read back, text measured on the paragraphs that are drawn, the conformance runs, a refusal answered with its restarts, a picture and a video"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "canvas-backend-impeller" "0.1.0")
               (:version "canvas-protocol" "0.12.0")
               (:version "cl-stack-impeller" "1.4.0.0")
               (:version "cl-stack-sdl3" "3.4.22.0")
               (:version "image-protocol" "0.4.0")
               (:version "image-backend-lisp" "0.1.0")
               (:version "process-protocol" "0.18.0")
               (:version "process-backend-uiop" "0.8.0")
               "cffi")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "session")
               (:file "drawing")
               (:file "scenes")
               (:file "demo")
               (:file "record")))
