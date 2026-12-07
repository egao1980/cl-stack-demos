(defpackage #:harness-demos-mocks/app
  (:use #:cl)
  (:local-nicknames (#:http #:cl-stack-http)
                    (#:dt #:datetime-protocol))
  (:documentation "The code under test: a rate-quoting service on the cl-stack-http
client and the datetime-protocol clock.")
  (:export #:*rates-url* #:*max-age* #:clear-cache
           #:rate-url #:parse-rate #:fetch-rate #:now-seconds #:cached-rate
           #:to-cents #:quote-price #:fetch-rates #:quote-or-page #:page-oncall))

(defpackage #:harness-demos-mocks/suite
  (:use #:cl #:rove #:rove/mock #:harness-demos-mocks/app)
  (:local-nicknames (#:http #:cl-stack-http)
                    (#:dt #:datetime-protocol))
  (:documentation "A plain Rove suite that tests the app with mocks (section 11)."))

(defpackage #:harness-demos-mocks
  (:use #:cl #:rove/mock #:harness-demos-mocks/app)
  (:local-nicknames (#:http #:cl-stack-http)
                    (#:hp #:http-protocol)
                    (#:dt #:datetime-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
