(defpackage #:harness-demos-template-html
  (:use #:cl)
  (:local-nicknames (#:tp #:template-protocol)
                    (#:j #:template-backend-jinja)
                    (#:th #:template-backend-html)
                    (#:html #:html-protocol))
  (:export #:run-demos))
