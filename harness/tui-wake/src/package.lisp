(defpackage #:harness-demos-tui-wake
  (:use #:cl)
  (:local-nicknames (#:tui #:stack-tui)
                    (#:tty #:tui-backend-tty)
                    (#:headless #:tui-backend-terminal)
                    (#:tp #:stack-terminal)
                    (#:pty #:stack-pty)
                    (#:process #:stack-process))
  (:export #:run-crawler #:child-main #:run-demos #:crawler-session))
