(defpackage #:harness-demos-decisions
  (:use #:cl)
  (:local-nicknames (#:dec #:decision-protocol)
                    (#:dbh #:decision-backend-http)
                    (#:ev #:eval-protocol)
                    (#:json #:json-protocol))
  (:export #:run-demos))
