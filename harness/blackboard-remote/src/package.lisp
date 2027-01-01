(defpackage #:harness-demos-blackboard-remote
  (:use #:cl #:blackboard-protocol)
  (:local-nicknames (#:mcp #:mcp-protocol)
                    (#:stdio #:mcp-backend-stdio)
                    (#:wire #:blackboard-wire)
                    (#:wire-mcp #:blackboard-wire/mcp))
  (:export #:run-demos
           #:serve-owner))
