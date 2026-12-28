(defpackage #:harness-demos-ui-theme
  (:use #:cl)
  (:local-nicknames (#:theme #:theme-protocol)
                    (#:canvas #:canvas-protocol)
                    (#:svg #:canvas-backend-svg)
                    (#:core #:ui-backend-rendered))
  (:export #:main))
