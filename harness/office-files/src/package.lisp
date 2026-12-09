(defpackage #:harness-demos-office-files
  (:use #:cl)
  (:local-nicknames (#:dx #:doc-extract-protocol)
                    (#:render #:doc-extract-render)
                    (#:crypto #:crypto-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
