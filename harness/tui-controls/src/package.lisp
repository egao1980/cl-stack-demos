(defpackage #:harness-demos-tui-controls
  (:use #:cl)
  (:local-nicknames (#:tui #:tui-protocol) (#:tp #:terminal-protocol)
                    (#:tl #:terminal-backend-lisp) (#:pp #:policy-protocol))
  (:export #:run-demos))
