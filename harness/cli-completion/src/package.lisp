(defpackage #:harness-demos-cli-completion
  (:use #:cl)
  (:local-nicknames (#:cli #:cli-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
