(defpackage #:harness-demos-git-remotes
  (:use #:cl)
  (:local-nicknames (#:rev #:revision-protocol)
                    (#:git #:revision-backend-git)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
