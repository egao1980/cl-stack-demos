(defpackage #:harness-demos-fixtures
  (:use #:cl #:rove-fixtures)
  (:export #:run-demos
           #:*log*
           #:say
           #:tmp-dir
           #:store
           #:counter
           #:store-put
           #:store-get))

(defpackage #:harness-demos-fixtures/suite
  (:use #:cl #:rove #:rove-fixtures)
  (:import-from #:harness-demos-fixtures
                #:say #:tmp-dir #:store #:counter #:store-put #:store-get))
