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
   #:start #:entry #:save
   ;; the evaluator
   #:start-evaluator #:stop-evaluator #:ask #:evaluator-idle-p #:evaluator-session
   ;; the program
   #:repl-program))
