(defpackage #:harness-demos-ui-miser
  (:use #:cl)
  (:local-nicknames (#:ui #:ui-protocol) (#:canvas #:canvas-protocol)
                    (#:headless #:stack-ui-headless))
  (:export #:energy #:reading #:+first-hour+ #:sizes #:run-headless))

