(defpackage #:harness-demos-file-locks
  (:use #:cl)
  (:local-nicknames (#:pl #:cl-stack-pathlib)
                    (#:buf #:buffer-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
