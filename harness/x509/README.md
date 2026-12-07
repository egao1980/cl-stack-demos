# X.509 demo: keys, a CA and leaves, PEM / DER, PKCS#8, PKCS#12, a real TLS listener

`harness-demos-x509` is a tour of **crypto-protocol 0.3.0** (X.509 and key files, [crypto-protocol#16](https://github.com/egao1980/crypto-protocol/issues/16)) on **crypto-backend-openssl 0.1.1**, both from GHCR. Every key and certificate is made fresh in each run and lives in a temporary directory (`<tmp>` in the output) that is removed at the end. The passwords are made up for the demo.

It builds a small PKI (a P-384 root CA, an EC P-256 leaf with DNS and IP SANs, an RSA leaf, a self-signed Ed25519 certificate), writes and reads every file format, checks the password conditions and the `use-password` restart, then serves the leaf on a loopback **io-socket** TLS listener to Lisp and Python clients that trust only the Lisp-made CA. PyCA `cryptography` and the `openssl` CLI read the Lisp-made files, and Lisp reads PyCA-made ones. The last section runs the same calls on the default backend, **crypto-backend-ironclad 0.2.2**.

Sections 1 to 5 are in [`src/keys-certs.lisp`](src/keys-certs.lisp), 6 and 7 in [`src/key-files.lisp`](src/key-files.lisp), 8 in [`src/tls.lisp`](src/tls.lisp), 9 in [`src/crosscheck.lisp`](src/crosscheck.lisp) with [`python/check.py`](python/check.py), 10 in [`src/ironclad.lisp`](src/ironclad.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, with the cl-repo sync and compile lines cut.

## Run

```bash
cd harness/x509
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-x509")' \
  --eval '(harness-demos-x509:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL, `cl-repo`, `uv` (Python 3 with `cryptography` for section 9, stdlib `ssl` for section 8) and the `openssl` CLI. No network: the TLS listener is on 127.0.0.1. A run takes a few seconds once `uv` has cached `cryptography`.

## What each section shows

1. **`generate-key-pair`.** RSA 2048 and 3072 (`:bits`), EC P-256 and P-384 (`:curve`), Ed25519, Ed448. Each row shows the key, its PKCS#8 and SPKI sizes and the time. The second value is the public key. `:dsa` signals `crypto-unsupported`, an unknown curve `crypto-error` with OpenSSL's reason.
2. **`make-certificate`.** A self-signed root CA (`:ca t :path-length 0`, `keyCertSign`/`cRLSign`, SHA-384), an EC leaf signed by it (serial `#x5eed0001`, SANs `DNS:localhost`, `DNS:x509-demo.test`, `IP:127.0.0.1`, `IP:::1`, server and client auth, 7 days), an RSA leaf, and a self-signed Ed25519 certificate with a URI SAN. A missing `:subject` and a private key passed as `:public-key` are refused.
3. **Readers and fingerprints.** Every `certificate-*` reader for the four certificates, SHA-256 and SHA-1 fingerprints, `certificate-valid-at-p` (now, +8 days, -1 hour), `certificate-self-issued-p`, `certificate-dns-names`. The IPv6 SAN reads back as `0:0:0:0:0:0:0:1`, not `::1` (see below).
4. **PEM and DER.** `encode-certificate` both ways, `load-certificate` from a PEM or DER pathname, string and octets (all six give the same DER), `encode-pem`, a leaf + CA bundle through `load-certificates`, `decode-pem` on a mixed bundle (public key, certificate, private key). Plain text, a key with no certificate, truncated DER, PEM with `:format :der`, non-ASCII text and empty input all signal `crypto-format-error`.
5. **`verify-certificate-signature`.** Five good signatures (against the CA certificate, the CA public key, and self-signed ones). Wrong issuers, a certificate with one SAN letter changed (it still parses, the SHA-256 changes), and one bit flipped in the signature all signal `crypto-authentication-error`.
6. **PKCS#8.** Plain PEM and DER, encrypted PEM and DER (AES-256-CBC, PBKDF2), traditional EC (SEC1) and RSA (PKCS#1), SPKI public keys; each loads back to the same key. Then the conditions:
   - no password → `crypto-password-required`; a `handler-bind` prints the restarts and calls `(use-password "…" c)`, and the key loads.
   - wrong password → `crypto-bad-password`; one handler for `crypto-key-error` walks a list of guesses (required, bad, bad, right) through `use-password`.
   - `invoke-restart-interactively` on `use-password` prompts `Password: ` on `*query-io*` and reads the line.
   - `use-password` with no restart active is a `crypto-key-error`; an encrypted traditional key is `crypto-unsupported`.
7. **PKCS#12.** `encode-pkcs12` with key, leaf, CA and a friendly name; `load-pkcs12` gives back the same key, leaf and `(CA)`. No password and a wrong one signal the same two conditions, and `use-password` recovers. A bundle with no password loads with none; a certificate-only bundle returns `(NIL NIL (CA))`.
8. **TLS on loopback.** `ios:tls-accept` serves the Lisp-made `leaf.pem` with the **encrypted** `leaf-key-enc.pem` and its password. Clients:
   - a Lisp cl+ssl client that trusts only `ca.pem` and checks the name `localhost`: verified, the peer SHA-256 is the leaf's, one line each way.
   - the same with the name `wrong.test`, and one that trusts the Ed25519 certificate instead of the CA: both refused (`unable-to-match-common-name`, `unable to get issuer`), and the server sees the alert.
   - Python `ssl` with `cafile=ca.pem` and `server_hostname` `127.0.0.1` (the IP SAN), `localhost` and `x509-demo.test`: TLS 1.3, verified, same SHA-256. With the system trust store instead: `CERTIFICATE_VERIFY_FAILED`.
9. **Cross-check.** [`python/check.py`](python/check.py) (`uv run --no-project --with cryptography`) reads the Lisp-made files and prints 61 fields (subject, issuer, serial, validity, SANs, key usage, EKU, basic constraints, signature OID, public key, SHA-256, signature by the issuer, key / certificate matches, the PKCS#12 contents). The Lisp side prints the same lines from its own reads and they are compared one by one. PyCA then writes its own EC P-384 certificate (SHA-384, IPv4 and IPv6 SANs), an encrypted PKCS#8 key and a PKCS#12 bundle; Lisp reads them (password through `use-password`) and 15 fields are compared the other way. The only difference either way is the IPv6 SAN text. Then `openssl verify -purpose sslserver` (both leaves OK, the wrong CA fails), `openssl x509` on the DER leaf (fields and the same SHA-256), `openssl pkey` decrypting the key (same public key PEM) and `openssl pkcs12 -info` (PBES2, PBKDF2, AES-256-CBC).
10. **The default backend.** The same 19 calls with `:backend` an `ironclad-crypto-backend`. Every PEM, certificate, key-file and PKCS#12 call signals `crypto-unsupported` ("… not implemented — load crypto-backend-openssl"), 14 in all. `encode-certificate :der` and `certificate-fingerprint` work, since they need only the DER slot and a digest. `generate-key-pair` makes Ironclad key objects for `:ed25519` and `:ecdsa-p256-sha256` (which the X.509 calls refuse with a `type-error`), `crypto-unsupported` for `:ec` and `:rsa`, and a 3072-bit RSA key for `:rsa-pss-sha256 :bits 3072` (an option it can't use, `:curve`, is `crypto-unsupported`). The README's mixed class (`openssl-crypto-backend` + `ironclad-crypto-backend`) loads certificates and seals data, and `sign` with the OpenSSL-made key signals `crypto-unsupported` (signing with it is crypto-protocol#18).

The summary line counts the checks: 81, none fail. The issues below were found by the first run and are fixed.

## Issues found

- **[egao1980/ip-protocol#3](https://github.com/egao1980/ip-protocol/issues/3)** (fixed in ip-protocol 0.1.1, crypto-backend-openssl 0.1.1). `ip-string` printed IPv6 in full, so an `(:ip "::1")` SAN read back as `"0:0:0:0:0:0:0:1"` and three checks failed (section 3, both directions of section 9). Now it writes RFC 5952 text (`::1`, `fd00::7`), as PyCA does. Python's stdlib `ssl` and the `openssl` CLI still print OpenSSL's own full form.
- **[egao1980/crypto-backend-ironclad#20](https://github.com/egao1980/crypto-backend-ironclad/issues/20)** (fixed in crypto-backend-ironclad 0.2.3). Raw Lisp errors instead of crypto conditions: `generate-key-pair :bits` gave `unknown-keyword-argument`, and `sign` with a crypto-protocol `private-key` gave `case-failure`. Now `:bits` works for RSA, other options and crypto-protocol key objects signal `crypto-unsupported`. Signing with OpenSSL keys itself is still [crypto-protocol#18](https://github.com/egao1980/crypto-protocol/issues/18).

Everything else matched: the chain, signatures, tamper checks, every key and bundle format in both directions, both password conditions with the restart, and the TLS handshakes from Lisp and Python.
