(defpackage #:harness-demos-ui-energy
  (:use #:cl)
  (:local-nicknames (#:energy #:harness-demos-ui-energy/model)
                    (#:picture #:harness-demos-ui-energy/picture)
                    (#:ui #:ui-protocol)
                    (#:canvas #:canvas-protocol)
                    (#:policy #:policy-protocol)
                    (#:webview #:ui-backend-webview)
                    (#:impeller #:ui-backend-impeller)
                    (#:bt #:bordeaux-threads))
  (:documentation "One home, shown as a web page and in a window at the same time.")
  (:export #:app #:app-home #:*view-rules* #:assistant-access #:ask-the-assistant #:*assistant*
           #:shown #:shown-run #:shown-backend #:open-page #:open-window #:close-view #:sizes #:theme #:show-home))
