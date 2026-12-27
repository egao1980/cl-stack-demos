(defpackage #:harness-demos-ui-energy/picture
  (:use #:cl)
  (:local-nicknames (#:energy #:harness-demos-ui-energy/model) (#:canvas #:canvas-protocol))
  (:documentation "What flows in one hour: as words, and as a picture that any canvas backend can draw.")
  (:export #:color #:flows #:flow-part #:flow-name #:flow-power #:flow-direction #:flow-words #:flow-level
           #:kilowatts #:percent #:places #:line-width #:flow-picture #:picture-words #:head-width))
