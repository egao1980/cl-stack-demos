(defpackage #:harness-demos-browser
  (:use #:cl)
  (:local-nicknames (#:b #:browser-protocol)
                    (#:pdf #:doc-extract-backend-pdf)
                    (#:dx #:doc-extract-protocol))
  (:export #:run-demos))
