(defpackage #:harness-demos-cl-repo-own-overlay
  (:use #:cl)
  (:local-nicknames (#:proc #:process-protocol)
                    (#:own #:cl-repository-client/own-overlay))
  (:export #:run-demos))
