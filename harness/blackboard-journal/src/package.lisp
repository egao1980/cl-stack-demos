(defpackage #:harness-demos-blackboard-journal
  (:use #:cl)
  (:local-nicknames (#:bb #:blackboard-protocol)
                    (#:bbj #:blackboard-journal)
                    (#:task #:task-protocol)
                    (#:conc #:concurrency-protocol))
  (:export #:run-demos))
