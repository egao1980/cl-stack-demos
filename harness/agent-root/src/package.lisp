(defpackage #:harness-demos-agent-root
  (:use #:cl)
  (:local-nicknames (#:p #:cl-stack-pathlib)
                    (#:at #:agent-tools)
                    (#:a #:ai-agent-protocol)
                    (#:llm #:llm-protocol)
                    (#:ev #:event-protocol)
                    (#:json #:json-protocol))
  (:export #:run-demos))
