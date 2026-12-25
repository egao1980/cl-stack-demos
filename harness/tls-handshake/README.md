# TLS client handshake with cl-stack-ssl

`harness-demos-tls-handshake` shows the **cl-stack-ssl 3.5.9.15** client handshake surface, the **3.5.9.16** `cl+ssl-error` type, the **3.5.9.17** BIO error-queue fix the **3.5.9.19** client stream with its TLS conditions and the **3.5.9.20** chain-only mode `:verify :chain` and the **3.5.9.28** `with-ssl-stream-io` ([egao1980/cl-stack-ssl#39](https://github.com/egao1980/cl-stack-ssl/issues/39), #48, #52, #54, #60, #63, #69). The client makes its own SSL* and drives it on two memory BIOs; the demo carries the ciphertext over an io-socket connection one TLS record at a time, as a proxy tunnel or an event loop would. The other end is Python's `ssl` module.

Code: [`src/demo.lisp`](src/demo.lisp), the BIO driver in [`src/client.lisp`](src/client.lisp), the Python server in [`python/tls_server.py`](python/tls_server.py). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published package. Fingerprints change per run: the PKI is made at run time.

## Run

Needs `uv` (Python for the server) and the `openssl` CLI (fingerprint cross-check).

```bash
cd harness/tls-handshake
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-tls-handshake")' \
  --eval '(uiop:quit (if (harness-demos-tls-handshake:run-demos) 0 1))' > demo-output.txt 2>&1
```

## What it shows

At startup, `openssl-library` and `openssl-library-pathname` from
`cl-stack-ssl` 3.5.9.22 report which libssl and libcrypto the process loaded.
The demo prints each CFFI name and the filename from its current path.

1. **Contexts.** A context that trusts only the demo CA, `cl+ssl:with-global-context` around it, `current-global-context` inside and outside, and a second thread that sees the default until it binds the context again.
2. **Handshake on memory BIOs.** `ssl-new`, `make-memory-bio`, `ssl-set-bio`, SNI `api.demo.test`, ALPN `h2` / `http/1.1`, `ssl-connect` driven to 1. The Python server reports the same SNI, ALPN, version and cipher (TLS 1.3, X25519MLKEM768). An ALPN offer with no common protocol gives NIL. `ping` → `pong` through the BIOs.
3. **Peer certificate.** `ssl-peer-certificate` → DER and verified-p, parsed with crypto-protocol, SHA-256 fingerprint equal to `openssl x509 -fingerprint -sha256`.
4. **`ssl-verify-peer`.** T for the right host; `ssl-verify-error` with no X509 code for `evil.test`; X509 error 20 under the system trust store, its reason equal to `verify-error-string`.
5. **A pin restart.** A rogue CA's certificate for the same name: the demo's `verify` offers `accept-pinned`; a handler takes it when the peer's SHA-256 is the pinned one, and declines for another pin.
6. **`ssl-io-error`.** A plain-HTTP peer: `SSL_connect`, code `:ssl`, `wrong version number` in the queue. The driver flushes the alert before `ssl-get-error`; since 3.5.9.17 `bio-read` keeps the error queue, so the reason survives ([cl-stack-ssl#54](https://github.com/egao1980/cl-stack-ssl/issues/54)).
7. **`cl+ssl-error`.** cl+ssl's own client stream (`:verify :required`) against the untrusted chain, the wrong name and the plain-HTTP peer: three different cl+ssl conditions, two of them not exported, all caught by `(cl-stack-ssl:cl+ssl-error (e) …)`.
8. **`make-tls-client-stream`** (3.5.9.19). One call over the io-socket descriptor: with the demo CA file and `api.demo.test`, ping → pong; `127.0.0.1` matched by the certificate's IP entry, no SNI sent (the Python server sees none). Refused with `ssl-verify-error` (a `tls-error`): another host name, the rogue CA under the demo CA file (X509 error 20), the demo CA under the OS store (20). The plain-HTTP peer: `tls-handshake-error` with cl+ssl's condition as `tls-error-cause`. No host name with verification on: a call error before any I/O; `:verify nil` accepts the rogue server. Chain only (3.5.9.20, `:verify :chain`): the demo CA file with the wrong name `evil.test`, and with no host name at all, gives pong; the rogue CA under the demo CA file and the demo CA under the OS store are still refused (X509 error 20). It trusts every certificate the CA issued: for a private CA that signs one service. A caller restart `trust-ca-file`: a handler answers `ssl-verify-error` under the OS store by retrying with the demo CA file.
9. **`with-ssl-stream-io`** (3.5.9.28, [cl-stack-ssl#69](https://github.com/egao1980/cl-stack-ssl/issues/69)). Raw `ssl-write` / `ssl-read` on the SSL* of cl+ssl's own client stream, once over a descriptor BIO (cl+ssl gets the descriptor) and once over cl+ssl's Lisp BIO (it gets the io-socket Lisp stream with `:unwrap-stream-p nil`, which is what ABCL always does). Inside the wrapper both give pong, and `:blocking nil` makes a read with nothing sent answer `:want-read` at once. On the Lisp BIO without the wrapper the same read fails with `:ssl`. An io-socket stream is refused with a `type-error` before the function runs.

Every expected value is checked; the summary counts failures and lists known bugs.
