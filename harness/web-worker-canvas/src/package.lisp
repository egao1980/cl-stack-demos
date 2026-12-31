(defpackage #:web-worker-canvas
  (:use #:cl)
  (:local-nicknames (#:worker #:cl-stack-web-worker)
                    (#:bridge #:js-bridge-protocol)
                    (#:canvas #:canvas-protocol)
                    (#:html #:canvas-backend-html))
  (:export #:start #:entry))
