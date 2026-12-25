# TLS on a Lisp whose sockets have no descriptor

`harness-demos-io-socket-tls-lisps` runs the same TLS code on SBCL and on CCL (and, at 0.13.0, Miser) with **io-socket 0.15.0** (package `stack-io-socket`, from GHCR). Before 0.13.0 `io-socket/tls` loaded its TLS file on SBCL only, so `tls-stream`, `wrap-tls` and `tls-accept` were undefined everywhere else ([io-protocol#72](https://github.com/egao1980/io-protocol/issues/72), PR [#79](https://github.com/egao1980/io-protocol/pull/79)). Since 0.15.0 the client side is one call too: `tls-connect` for TCP, `wrap-tls-client` for a raw stream you already have ([io-protocol#78](https://github.com/egao1980/io-protocol/issues/78), PR [#92](https://github.com/egao1980/io-protocol/pull/92)).

```lisp
(cl+ssl:with-global-context ((cl+ssl:make-context :verify-location crt
                                                  :verify-mode cl+ssl:+ssl-verify-peer+)
                             :auto-free-p t)
  (stack-io-socket:tls-connect "127.0.0.1" port :hostname "localhost" :verify :required
                                                :connect-timeout 5 :handshake-timeout 10))
;; → a tls-stream, on the descriptor (SBCL) or on memory BIOs (CCL, Miser, ECL)
```

A `tls-stream` now has two transports, chosen by `(deadline-stream-fd raw)`:

- **descriptor**: an SBCL socket. OpenSSL reads and writes the descriptor.
- **memory BIOs**: a raw stream with no descriptor (Miser, CCL, ECL; a Windows named pipe on any Lisp). OpenSSL reads and writes two memory buffers, and io-socket moves the ciphertext through the raw stream's own bounded reads and writes.

[`demo-output.txt`](demo-output.txt) holds the last run on each Lisp (SBCL and CCL on macOS, io-socket 0.15.0 from GHCR; the 0.13.0 Windows SBCL and Miser runs are in its git history), from the version line on. Each `[ok]` line is a check; the last line counts them. Everything is loopback. The certificate is made at run time with `openssl` in a directory that is deleted afterwards.

## Run

SBCL (the same line works in PowerShell and a POSIX shell):

```
cd harness/io-socket-tls-lisps
cl-repo run -- sbcl --non-interactive --no-userinit --eval "(require 'asdf)" --eval "(asdf:load-system :harness-demos-io-socket-tls-lisps)" --eval "(uiop:quit (if (harness-demos-io-socket-tls-lisps:run-demos) 0 1))"
```

CCL: `cl-repo ros -L ccl-bin/1.14 run -- --eval "(require 'asdf)" --eval "(asdf:load-system :harness-demos-io-socket-tls-lisps)" --eval "(uiop:quit (if (harness-demos-io-socket-tls-lisps:run-demos) 0 1))"`.

Miser at 0.13.0 (a Roswell fork build) was started by hand: `ros +Q -L miser/fork-d43e4d2-ffi run -- --load run.lisp`, where `run.lisp` sets the ASDF source registry to this folder, an io-protocol checkout at 0.13.0 and the systems `cl-repo test io-socket --lisp miser/fork-d43e4d2-ffi` had installed for Miser, then loads the system and calls `run-demos`. The Miser part of `demo-output.txt` is that run, not a `cl-repo run`.

Needs `openssl` on the PATH. About 10 s after loading.

## What each part shows

All of it is in [`src/demo.lisp`](src/demo.lisp); none of it is conditional on the Lisp except part 5.

| Part | Shows |
|---|---|
| 1 | `tls-accept` on the server and `tls-connect` with `:verify :required` on the client. Neither side has per-Lisp code: both pick the descriptor where there is one, else the raw stream inside `with-tls-io`. The demo prints which transport the Lisp uses. |
| 2 | One connection, a reader thread and a writer thread: 2 MiB out and back while both run. The writer ends with `tls-close-notify` (new in 0.13.0), a TLS half close: the echo still arrives, then a clean end of file. A write after it signals `tls-error`. |
| 3 | Failure path. The peer ends with a TCP FIN and no close_notify. With `:strict-eof t` the read signals `tls-ragged-eof-error`; the handler invokes `continue` and the read returns end of file. |
| 4 | Failure path. A silent peer: `io-read-timeout` after 0.5 s, the handler invokes `extend-deadline` twice, the third timeout is caught. The stream is still usable and reads the late line. |
| 5 | TLS over a Windows named pipe (`pipe-connect`, then `wrap-tls-client`): the memory transport on SBCL too. Skipped elsewhere. |
| 6 | Failure paths of the client handshake *(0.15.0)*. A plain-text server: `tls-handshake-error`, the cl+ssl condition as its cause, and the socket is closed. An untrusted certificate with `:verify :required`: `tls-handshake-error` with the verify error. A silent server with `:handshake-timeout 0.5`: an `io-timeout` after 0.5 s. |

## What the demo found

- A Windows `openssl` whose built-in `openssl.cnf` path doesn't exist fails `openssl req` when started from Miser. The demo passes its own two-line `-config`.
- The demo's certificate paths are set, not bound: a special bound with `let` isn't seen by the threads the demo starts.

## Limits

- 0.15.0 run on SBCL 2.6.11 and CCL 1.14, both on macOS (arm64). 0.13.0 ran on SBCL 2.6.11 and Miser fork d43e4d2 on Windows 11. ABCL loads no OpenSSL.
- TLS 1.3: the server's handshake ends before the client checks the certificate, so in part 6 the server learns of the refusal on its first read (`tls-io-error` on SBCL, `tls-handshake-error` on CCL).
