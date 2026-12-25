(defpackage #:harness-demos-cli-completion
  (:use #:cl)
  (:local-nicknames (#:cli #:cli-protocol)
                    (#:proc #:process-protocol)
                    (#:notes #:harness-demos-cli-completion.notes))
  (:export #:run-demos))
