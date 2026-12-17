(defsystem "harness-demos-jwk"
  :version "0.2.0"
  :description "Demo of crypto-protocol 0.11.0's JWK-PUBLIC-KEY (RFC 7517 / 7518 / 8037): a JWKS read with json-protocol, each key imported or skipped through a SKIP-KEY restart (unsupported kty, malformed or off-curve EC keys), then the RFC 7515 A.2 / A.3 and RFC 8037 A.4 JWS signatures verified with the imported keys on crypto-backend-ironclad, and a tampered payload refused. Then cl-stack-oauth2 0.4.0: ID tokens (Nimbus-made) checked against a JWKS fetched from a loopback endpoint, keys chosen by kid and alg, a rate-limited refetch, and the USE-CACHED-KEYS restart when the endpoint is down"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "crypto-protocol" "0.11.0")
               (:version "crypto-backend-ironclad" "0.6.0")
               (:version "json-protocol" "0.4.0")
               (:version "json-backend-jzon" "0.4.0")
               (:version "cl-stack-oauth2" "0.4.0")
               "cl-stack-jwt"
               "http-protocol"
               "encoding-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "oidc")))
