(defpackage #:harness-demos-repl
  (:use #:cl #:repl-protocol)
  (:local-nicknames (#:proc #:process-protocol))
  (:export #:run-demos))
