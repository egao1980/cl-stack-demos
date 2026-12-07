(defpackage #:harness-demos-sysinfo
  (:use #:cl)
  (:local-nicknames (#:si #:sysinfo-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
