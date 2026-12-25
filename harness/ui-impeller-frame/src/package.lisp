(defpackage #:harness-demos-ui-impeller-frame
  (:use #:cl)
  (:local-nicknames (#:sdl3 #:cl-stack-sdl3)
                    (#:sdl #:cl-stack-sdl3.ffi)
                    (#:impeller #:cl-stack-impeller)
                    (#:ffi #:cl-stack-impeller.ffi)
                    (#:image #:stack-image)
                    (#:bt #:bordeaux-threads))
  (:export #:run-demos #:main #:record))
