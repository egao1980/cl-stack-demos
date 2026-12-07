# io-socket Unix-domain sockets and tls-stream-info

`harness-demos-unix-sockets` exercises **io-socket 0.8.0** (package `stack-io-socket`) from GHCR on macOS:

- Unix-domain stream sockets ([io-protocol#21](https://github.com/egao1980/io-protocol/issues/21), PR [#32](https://github.com/egao1980/io-protocol/pull/32)): `unix-listen`, `with-unix-listener`, `unix-connect`, `socket-peer-credentials`, `socket-listener-path`. The streams and listeners are the same `deadline-stream` and `socket-listener` as TCP, so timeouts, `*io-deadline*`, `extend-deadline`, `close-listener` and `tls-accept` work unchanged.
- `tls-stream-info` ([io-protocol#31](https://github.com/egao1980/io-protocol/issues/31)): version, cipher and key-share group of a TLS stream, read under the stream's lock (needs cl-stack-ssl 3.5.9.9).

Everything runs with real sockets, real threads and real child processes (`nc -U`, Python through `uv`). Socket files go in a fresh directory under `/tmp`, shown as `<tmp>/`: a macOS `sun_path` holds 104 octets, and `$TMPDIR` alone is about 50. The TLS certificate is made at run time with `openssl req`. Python peers are stdlib only ([`python/peer.py`](python/peer.py)), run with `uv run --no-project --python 3.15` (3.15 for `SSLSocket.group()`).

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut. Each `[ok]` line is a check; the last line counts them.

## Run

```bash
cd harness/unix-sockets
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-unix-sockets")' \
  --eval '(harness-demos-unix-sockets:run-demos)' > demo-output.txt 2>&1
```

Needs `openssl`, `nc` and `uv` on the PATH. About 5 s once uv has Python 3.15 cached. No network: Unix sockets only, plus one TCP loopback stream in demo 2.

## What each demo shows

1. **`with-unix-listener` with `:mode #o600`.** `socket-listener-path` is the path, `-port` and `-host` are NIL. `lstat` and `stat(1)` show `srw-------`. A Lisp client thread (`unix-connect`) sends three lines, one in Cyrillic, and gets `echo: <line>` back. After the body the socket file is gone. Without `:mode` the file gets `srwxr-xr-x` (bind and the umask 022); `:mode #o660` with a pathname gives `srw-rw----`. A mode over 12 bits is a `type-error` before anything is made.
2. **`socket-peer-credentials`** (macOS: `getpeereid` + `LOCAL_PEERPID`). A client thread in this SBCL: both ends report this process's pid, uid and gid (`id -u`, `id -g`). A child `nc -U <path>` started with `proc:launch`: the peer pid is `proc:pid` of the child. On a closed stream: `io-socket-error`.
   - **Known bug, [io-protocol#35](https://github.com/egao1980/io-protocol/issues/35).** On a TCP stream it returns `(:UID 0 :GID 0)`, where the docstring promises an `io-socket-error`. macOS `getpeereid` succeeds on TCP with uid 0 / gid 0 (root), checked from Python ctypes too, and the failed `LOCAL_PEERPID` only drops `:pid`. The demo prints the result and a `KNOWN BUG` line; the check turns `[ok]` once it signals.
3. **Timeouts and `*io-deadline*` on a Unix stream.** `socket-accept :timeout 0.3` → `io-accept-timeout`. A read with `:read-timeout 0.3`, the server writing at 0.8 s: a `handler-bind` invokes `(extend-deadline 0.3 c)` twice, then the octet arrives; with no handler, `io-read-timeout` at 0.3 s. `with-io-deadline 0.4` binds `*io-deadline*` (an absolute tick; `io-deadline-remaining` → 0.4) and beats a stream `:read-timeout 10`. A handler outside `with-io-deadline 0.3` extends it once. `:write-timeout 0.3` with a server that never reads → `io-write-timeout` after a few KiB (macOS Unix socket buffers are small); a 4 MiB write to a server that starts reading at 1.0 s finishes after two `extend-deadline` calls. A full backlog: macOS refuses at once (`ECONNREFUSED`), so `:connect-timeout` is not reached there; Linux says `EAGAIN`, which `unix-connect` retries until the timeout.
4. **Stale, live, and other files.** A socket file left behind by a crashed server (bound, closed, not unlinked): `unix-connect` → `io-socket-error` 61 (ECONNREFUSED); `unix-listen :unlink-stale nil` refuses it; the default replaces it (new inode, mode #o600, echo works). A second `unix-listen` on a live listener → `io-socket-error` 48 "address in use: a listener answers there"; the file keeps its inode, the live listener sees the one liveness probe (accept, then end of file) and keeps serving. A regular file or a directory in the way → `io-socket-error` "a file that is not a socket is in the way", left untouched. A 126-octet path → `io-socket-error` "path too long … at most 103" before any system call. Nothing at the path → errno 2. `:abstract t` → "abstract socket names are Linux only".
5. **`close-listener`.** From another thread it wakes an acceptor blocked with no timeout (NIL; the close itself takes about 2 ms) and removes the file. After it: `open-listener-p` NIL, `socket-accept` NIL, a second close T, `unix-connect` errno 2. If someone unlinked the file and another listener took the path, closing the first one leaves the second one's file (it checks the inode it made).
6. **`tls-accept` over a Unix socket, `tls-stream-info`.** An EC P-256 certificate for localhost. A Lisp client: `unix-connect`, cl+ssl verifying the certificate for `localhost`, `wrap-tls`. Both ends: `(:VERSION "TLSv1.3" :CIPHER "TLS_AES_256_GCM_SHA384" :GROUP "X25519MLKEM768")`, the hybrid post-quantum key share; NIL once closed. Peer credentials through `tls-stream-raw`. A client that sends plain text → `tls-handshake-error` (cause a cl+ssl `ssl-error-ssl`); the listener stays open and serves the next TLS client.
7. **64 concurrent clients × 25 lines** on one listener (`:backlog 128`), one handler thread per accepted stream: 1600 round trips in a few tens of ms, every client gets its own echoes.
8. **Python cross-check** (Python 3.15.2, OpenSSL 3.5.9).
   - A `socket.AF_UNIX` client → the Lisp listener: Lisp's peer pid is Python's own `os.getpid()` (not uv's, its parent), and Python's `LOCAL_PEERPID` of the listener is this SBCL. Three lines echoed, UTF-8 included.
   - Lisp `unix-connect` → `multiprocessing.connection.Listener(family='AF_UNIX')`: Lisp writes its frames (4-octet big-endian length), Python `recv_bytes` / `send_bytes(msg.upper())`. `bytes.upper()` is ASCII-only, so the Cyrillic frame comes back as sent. Each side reports the other's pid. Python's listener removes its socket file on close.
   - `multiprocessing.connection.Client` → the Lisp listener: frames of 9, 14 and 70000 octets come back through `string-upcase` (Cyrillic upper-cased too).
   - Python `ssl` over AF_UNIX → Lisp `tls-accept`: Python verifies the certificate; both sides print `TLSv1.3 TLS_AES_256_GCM_SHA384 X25519MLKEM768`. Python closes without close_notify, which reads as end of file with `tls-stream-ragged-eof-p` T.
   - The Lisp TLS client over `unix-connect` → a Python `ssl` server on AF_UNIX: the same version, cipher and group on both sides.

## What runs only on Linux or Windows

This demo runs on macOS. What it cannot show here is in io-socket's own tests, which CI runs on Linux, macOS and Windows ([`tests/socket/unix-test.lisp`](https://github.com/egao1980/io-protocol/blob/main/tests/socket/unix-test.lisp), [`tests/socket/pipe-test.lisp`](https://github.com/egao1980/io-protocol/blob/main/tests/socket/pipe-test.lisp)):

- **Linux only.** Abstract names (`:abstract t`, or a path that starts with NUL as Python spells it): no file, no mode, nothing to remove. `socket-peer-credentials` through `SO_PEERCRED` (`:pid :uid :gid`). A full backlog gives `EAGAIN`, which `unix-connect` retries within `:connect-timeout`. On macOS demo 4 shows the abstract name refused.
- **Windows only.** AF_UNIX (Windows 10 1803+) through a small sb-bsd-sockets class; `:mode` is ignored (the file takes its directory's ACL); peer pid from `SIO_AF_UNIX_GETPEERPID`. Named pipes: `pipe-listen` / `pipe-connect` (`"svc"` = `\\.\pipe\svc`), `:message t` for Python `multiprocessing.connection` clients, peer pid from `GetNamedPipe*ProcessId`. TLS needs a socket descriptor, so it does not run over a pipe.
- **macOS / BSD** (shown here): `getpeereid`, plus `LOCAL_PEERPID` on macOS; paths up to 103 octets; `close-listener` wakes accept with one connect to the path.
