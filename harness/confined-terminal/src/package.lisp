(defpackage #:harness-demos-confined-terminal
  (:use #:cl)
  (:local-nicknames (#:pty #:pty-protocol)
                    (#:sc #:compute-protocol)
                    (#:seatbelt #:compute-backend-seatbelt)
                    (#:at #:agent-tools))
  (:export #:run-demos))
