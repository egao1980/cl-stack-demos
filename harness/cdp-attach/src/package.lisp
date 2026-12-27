(defpackage #:harness-demos-cdp-attach
  (:use #:cl #:repl-protocol #:repl-backend-cdp)
  (:local-nicknames (#:proc #:process-protocol))
  (:export #:run-demos))
