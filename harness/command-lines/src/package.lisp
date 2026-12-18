(defpackage #:harness-demos-command-lines
  (:use #:cl)
  (:local-nicknames (#:proc #:process-protocol)
                    (#:fs #:cl-stack-pathlib))
  (:export #:run-demos))
