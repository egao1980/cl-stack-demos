(defpackage #:web-worker-notes
  (:use #:cl)
  (:local-nicknames (#:bridge #:js-bridge-protocol)
                    (#:path #:cl-stack-pathlib)
                    (#:storage #:web-worker-storage)
                    (#:worker #:cl-stack-web-worker))
  (:export #:start #:entry))
