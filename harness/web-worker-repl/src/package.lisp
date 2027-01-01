(defpackage #:web-worker-repl
  (:use #:cl)
  (:local-nicknames (#:bridge #:js-bridge-protocol)
                    (#:conc #:concurrency-protocol)
                    (#:event #:event-protocol)
                    (#:headless #:stack-ui-headless)
                    (#:ui #:ui-protocol)
                    (#:wire #:ui-wire)
                    (#:worker #:cl-stack-web-worker))
  (:export
   ;; what the worker calls
   #:start #:entry
   ;; the evaluator
   #:start-evaluator #:stop-evaluator #:ask
   ;; the program
   #:repl-program))
