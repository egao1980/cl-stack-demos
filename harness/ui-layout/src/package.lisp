(defpackage #:harness-demos-ui-layout
  (:use #:cl #:ui-layout)
  (:local-nicknames (#:ui #:ui-protocol)
                    (#:headless #:ui-protocol/headless)
                    (#:layout-headless #:ui-layout/headless)
                    (#:gallery #:ui-layout/gallery)
                    (#:opt #:optimize-protocol)
                    (#:acceptance #:optimize-protocol/acceptance)
                    (#:log #:stack-log)
                    (#:wire #:ui-wire)
                    (#:json #:json-protocol))
  (:export #:run-demos
           ;; for the films
           #:mail #:open-mail #:shown-constraints #:show-panes #:agent-rules
           #:walk #:*walk-stops* #:*walk-text*
           #:remote-view #:connect-view #:view-name #:view-width #:view-height
           #:pane-rectangle #:resize-view #:report-all #:report-wrapped
           #:send-answer #:run-turn #:view-turn))
