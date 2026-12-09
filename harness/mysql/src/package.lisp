(defpackage #:harness-demos-mysql
  (:use #:cl)
  (:local-nicknames (#:my #:mysql-protocol)
                    (#:sql #:sql-protocol)
                    (#:q #:sql-query)
                    (#:qm #:sql-query-mysql)
                    (#:dt #:stack-datetime)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
