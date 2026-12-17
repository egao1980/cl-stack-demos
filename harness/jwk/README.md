# JWK demo: crypto-protocol's `jwk-public-key`

`harness-demos-jwk` shows **crypto-protocol 0.11.0**'s `jwk-public-key` (RFC 7517 / 7518 / 8037, egao1980/crypto-protocol#37) from GHCR, on crypto-backend-ironclad 0.5.0. This is the call cl-stack-oauth2 needs to check an ID token against a provider's JWKS (egao1980/cl-stack-oauth2#15).

Everything is in [`src/demo.lisp`](src/demo.lisp); the inputs are [`fixtures/jwks.json`](fixtures/jwks.json) and [`fixtures/jws.txt`](fixtures/jws.txt). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/jwk
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-jwk")' \
  --eval '(harness-demos-jwk:run-demos)' > demo-output.txt 2>&1
```

## What each section shows

1. **JWKS import.** The JWKS is read with json-protocol (jzon backend) into hash-tables and passed to `jwk-public-key` as is. It holds the RFC 7517 A.1 EC and RSA keys, the RFC 7515 A.2 (RSA) and A.3 (EC, with its private `d`, which is ignored) keys, the RFC 8037 A.2 Ed25519 key, an HMAC `oct` key, an EC key with a short `x` and one whose point is not on P-256. Each key is imported under a `skip-key` restart; a `handler-bind` on `crypto-jwk-error` prints the condition and invokes it. The `oct` key gives `crypto-jwk-unsupported` (member `kty`), the short one `crypto-jwk-error` (member `x`), the off-curve one `crypto-jwk-error`. No report carries the HMAC secret. 5 of 8 keys import; each is printed with its size and the SHA-256 of its SubjectPublicKeyInfo.
2. **JWS verification.** The RFC 7515 A.2 (RS256), A.3 (ES256) and RFC 8037 A.4 (EdDSA) compact JWS are verified with `crypto-protocol:verify` and the keys imported in section 1. One changed payload character: `crypto-authentication-error`.

11 checks.

## Issues found

None. `password-needs-rehash` (secrets-protocol 0.2.0) has no demo yet: the Ironclad backend does not implement it (egao1980/crypto-backend-ironclad#32).
