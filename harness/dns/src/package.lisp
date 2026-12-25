(defpackage #:harness-demos-dns
  (:use #:cl #:dns-protocol)
  (:local-nicknames (#:stub #:dns-backend-stub)
                    (#:dot #:dns-backend-dot)
                    (#:cp #:crypto-protocol)
                    (#:ios #:io-socket)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
