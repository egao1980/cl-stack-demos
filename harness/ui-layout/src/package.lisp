(defpackage #:harness-demos-ui-layout
  (:use #:cl #:ui-layout)
  (:local-nicknames (#:ui #:ui-protocol)
                    (#:headless #:ui-protocol/headless)
                    (#:layout-headless #:ui-layout/headless)
                    (#:gallery #:ui-layout/gallery)
                    (#:opt #:optimize-protocol)
                    (#:acceptance #:optimize-protocol/acceptance)
                    (#:log #:stack-log))
  (:export #:run-demos
           ;; for the film
           #:mail #:open-mail #:shown-constraints #:show-panes #:agent-rules))
