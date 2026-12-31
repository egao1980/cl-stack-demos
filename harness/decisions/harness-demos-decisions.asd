(defsystem "harness-demos-decisions"
  :version "0.4.0"
  :description "Demo of decision-protocol 0.3.0, decision-backend-http 0.2.1 and eval-protocol 0.4.0: typed questions to a small local decision model (llama-server, /v1/systemone), coherence, flip rate and a fitted calibration map measured on it, image and box requests for Jev and OpenAI, refusals, failures with their restarts, and a chat model used as a decision model through its token log probabilities"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "decision-protocol" "0.4.0")
               (:version "decision-backend-http" "0.4.0")
               (:version "eval-protocol" "0.4.0")
               (:version "decision-protocol/llm" "0.4.0")
               (:version "llm-protocol-openai" "0.13.0")
               (:version "cl-stack-config" "0.3.2")
               "json-protocol"
               "http-backend-async"
               "event-backend-libuv"
               "process-backend-uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
