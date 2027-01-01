(defpackage #:web-worker-repl/tests
  (:use #:cl #:rove #:web-worker-repl)
  (:local-nicknames (#:conc #:concurrency-protocol)
                    (#:headless #:stack-ui-headless)
                    (#:ui #:ui-protocol)))
