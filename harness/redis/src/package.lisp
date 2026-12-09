(defpackage #:harness-demos-redis
  (:use #:cl)
  (:local-nicknames (#:r #:redis-protocol)
                    (#:cache #:cache-protocol)
                    (#:rcache #:cache-backend-redis)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
