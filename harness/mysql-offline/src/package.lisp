(defpackage #:harness-demos-mysql-offline
  (:use #:cl)
  (:local-nicknames (#:my #:mysql-protocol)
                    (#:orm #:sql-orm)
                    (#:sq #:sql-query)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
