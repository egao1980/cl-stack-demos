(defpackage #:harness-demos-ui-energy/stage
  (:use #:cl)
  (:local-nicknames (#:energy #:harness-demos-ui-energy/model)
                    (#:app #:harness-demos-ui-energy)
                    (#:ui #:ui-protocol)
                    (#:core #:ui-backend-rendered)
                    (#:impeller #:ui-backend-impeller)
                    (#:webview #:ui-backend-webview)
                    (#:browser #:browser-protocol)
                    (#:image #:image-protocol)
                    (#:process #:process-protocol))
  (:documentation "One home on two stages, a page in a headless browser and a hidden window, and a person's
hand in each: for the tests, the pictures and the film.")
  (:export #:stage #:stage-home #:stage-page #:stage-window #:stage-browser #:with-stage #:wait-until
           #:page-text #:page-press #:page-choose #:page-picture #:page-size
           #:window-text #:window-press #:window-choose #:window-picture #:save-pictures #:make-film #:main #:measure))
