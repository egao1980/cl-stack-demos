(defsystem "harness-demos-ui-iup"
  :version "0.1.0"
  :description "Demo of ui-backend-iup 0.1.0 (ui-protocol on IUP 4 native widgets, cl-stack-iup 4.0.0.2): every gallery program in a real native window, driven from a second thread by key path, its native state read back; the missing native library with its condition and restarts; UI-CAPTURE refused as unsupported"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-iup" "0.1.0")
               (:version "cl-stack-iup" "4.0.0.2")
               (:version "ui-protocol" "0.3.0")
               (:version "log-protocol" "0.1.4")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "canvas-protocol"
               "cffi"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))

(defsystem "harness-demos-ui-iup/sizes"
  :version "0.2.0"
  :description "Demo of ui-backend-iup 0.4.0: a textarea and a code block with their lines, fields that line up, a window that stops growing at the work area and scrolls; on a private desktop on Windows, with a film of it"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-iup" "0.4.2")
               (:version "cl-stack-iup" "4.0.0.3")
               (:version "ui-protocol" "0.14.0")
               (:version "cl-stack-accesskit/desktop" "0.24.0.0")
               "cffi")
  :pathname "src"
  :components ((:file "sizes")))

(defsystem "harness-demos-ui-iup/drawing"
  :version "0.1.0"
  :description "Demo of cl-stack-iup 4.0.0.4: a slider, a button and a wheel drawn on an IUP canvas with IupDraw, worked by the key codes of iupkey.h and read back as pictures; on a private desktop on Windows, with a film of it"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-iup" "4.0.0.4")
               (:version "cl-stack-accesskit/desktop" "0.24.0.0")
               "cffi")
  :pathname "src"
  :components ((:file "drawing")))
