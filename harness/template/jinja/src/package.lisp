(defpackage #:harness-demos-template-jinja
  (:use #:cl)
  (:local-nicknames (#:tp #:template-protocol)
                    (#:j #:template-backend-jinja))
  (:export #:run-demos))
