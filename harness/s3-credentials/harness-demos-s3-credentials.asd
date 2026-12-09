(defsystem "harness-demos-s3-credentials"
  :version "0.1.0"
  :description "Demo of crypto-protocol 0.8.0's built-in SHA-1 / HMAC-SHA1 (TOTP, RFC 6238 vectors, no backend) and object-store-backend-s3 0.5.0's botocore credential chain against an in-process stub (http-server-protocol) playing the ECS container endpoint, IMDSv2, STS and AWS SSO: which provider wins as the environment changes, the sso-session token refresh rewriting the cache file, and AWS_ENDPOINT_URL_S3 moving a signed GET. No real AWS."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "crypto-protocol" "0.8.0")
               (:version "object-store-backend-s3" "0.5.0")
               "object-store-protocol"
               (:version "encoding-protocol" "0.3.0")
               (:version "json-protocol" "0.3.0")
               "json-backend-jzon"
               (:version "datetime-protocol" "0.6.0")
               "http-protocol"
               "http-server-protocol"
               (:version "http-server-backend-hunchentoot" "0.6.0")
               (:version "http-backend-async" "0.5.2")
               "event-backend-libuv"
               "usocket"
               "quri")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "stub")
               (:file "demo")))
