(defpackage #:harness-demos-dns
  (:use #:cl #:dns-protocol)
  (:local-nicknames (#:stub #:dns-backend-stub)
                    (#:ios #:io-socket)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
