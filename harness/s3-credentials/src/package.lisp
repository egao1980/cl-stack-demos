(defpackage #:harness-demos-s3-credentials
  (:use #:cl)
  (:local-nicknames (#:s3 #:object-store-backend-s3)
                    (#:store #:object-store-protocol)
                    (#:crypto #:crypto-protocol)
                    (#:enc #:encoding-protocol)
                    (#:json #:json-protocol)
                    (#:dt #:datetime-protocol))
  (:export #:run-demos))
