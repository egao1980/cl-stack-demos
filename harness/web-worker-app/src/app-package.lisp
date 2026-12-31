(defpackage #:web-worker-app
  (:use #:cl)
  (:local-nicknames (#:worker #:cl-stack-web-worker)
                    (#:bridge #:js-bridge-protocol)
                    (#:event #:event-protocol)
                    (#:config #:cl-stack-config))
  (:export #:main #:start #:entry #:*reminders*))
