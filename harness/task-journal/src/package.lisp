(defpackage #:harness-demos-task-journal
  (:use #:cl)
  (:local-nicknames (#:task #:task-protocol)
                    (#:conc #:concurrency-protocol))
  (:export #:run-demos))
