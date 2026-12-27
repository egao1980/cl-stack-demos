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
           ;; for the films and the measurement
           #:mail #:open-mail #:shown-constraints #:show-panes #:agent-rules
           #:walk #:*walk-stops* #:*walk-text*
           #:layout-endpoint #:remote-view #:connect-view #:link-view #:break-link
           #:view-name #:view-width #:view-height #:view-wire
           #:pane-rectangle #:text-height #:say-size #:resize-view #:report-all #:report-wrapped
           #:run-turn #:view-turn))
