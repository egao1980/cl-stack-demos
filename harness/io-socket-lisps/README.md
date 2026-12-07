# io-socket on four Lisps: UDP, multicast, Unix sockets, and a cross-Lisp matrix

`harness-demos-io-socket-lisps` runs one small tour of **io-socket 0.10.1** (package `stack-io-socket`, from GHCR) on **SBCL, CCL, ECL and ABCL** on macOS, then has each Lisp talk to each other Lisp, with Python as a fifth peer:

- UDP and Unix sockets on CCL, ECL and ABCL ([io-protocol#34](https://github.com/egao1980/io-protocol/issues/34), PRs [#37](https://github.com/egao1980/io-protocol/pull/37), [#38](https://github.com/egao1980/io-protocol/pull/38)).
- Multicast on CCL, ECL and ABCL ([#39](https://github.com/egao1980/io-protocol/issues/39), PR [#40](https://github.com/egao1980/io-protocol/pull/40)).
- `socket-peer-credentials` on a TCP stream refused with `io-socket-error` ([#35](https://github.com/egao1980/io-protocol/issues/35)).
- IPv6 on ECL signals `io-unimplemented`, and a refused IPv6 connect on CCL has its error code ([#41](https://github.com/egao1980/io-protocol/issues/41), [#42](https://github.com/egao1980/io-protocol/issues/42), PR [#43](https://github.com/egao1980/io-protocol/pull/43), 0.10.1). This demo found both in 0.10.0.

The last part prints a per-Lisp table and compares it with the "Per Lisp" table of the [io-socket README](https://github.com/egao1980/io-protocol#unix-domain-sockets-and-windows-named-pipes-080-unix-sockets-on-ccl-ecl-abcl-since-090). Everything is loopback: 127.0.0.1, ::1, a loopback multicast group (TTL 1), and Unix sockets in a fresh directory under `/tmp`, shown as `<tmp>/`.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut. Each `[ok]` line is a check; the last line counts them.

## Run

```bash
cd harness/io-socket-lisps
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-io-socket-lisps")' \
  --eval '(harness-demos-io-socket-lisps:run-demos)' > demo-output.txt 2>&1
```

Needs `ros` with `ccl-bin/1.14` and `abcl-bin`, `ecl` on the PATH (Homebrew), and `uv`. About 90 s; most of it is CCL, ECL and ABCL starting up and loading, 23 times in all.

**How the other Lisps are started.** The SBCL that `cl-repo run` starts is the driver. It runs the SBCL tour itself, then starts each other Lisp as a child: `ros +Q -L ccl-bin/1.14 run -- --eval …`, `ecl -norc -eval …`, `ros +Q -L abcl-bin run -- --eval …`. The first form each child evaluates is cl-repo's own startup form, rebuilt from the driver's ASDF configuration: the same source registry over the cl-repo-synced GHCR tree, the same fasl root, and cl-repo's fasl lock. So the children load exactly the packages `cl-repo run` gave SBCL, without a second `cl-repo run` per child. Running one Lisp's tour straight through cl-repo works too:

```bash
cl-repo run -- ecl -norc -eval '(asdf:load-system "harness-demos-io-socket-lisps")' \
  -eval '(harness-demos-io-socket-lisps:lisp-demos-main "/tmp/")'
cl-repo run -- ros -L ccl-bin/1.14 run -- --eval '(asdf:load-system "harness-demos-io-socket-lisps")' \
  --eval '(harness-demos-io-socket-lisps:lisp-demos-main "/tmp/")' < /dev/null
cl-repo run -- ros -L abcl-bin run -- --eval '(asdf:load-system "harness-demos-io-socket-lisps")' \
  --eval '(harness-demos-io-socket-lisps:lisp-demos-main "/tmp/")' < /dev/null
```

(`cl-repo ccl` needs a `ccl` on the PATH; Roswell's `ccl-bin` isn't one, so CCL goes through `ros`. Running `cl-repo.ros` itself under CCL fails, [cl-repository#355](https://github.com/egao1980/cl-repository/issues/355); `cl-repo run` keeps the client on SBCL and only starts the other Lisp.)

At most one child Lisp runs during part 1. During the matrix there are two at a time: the server and one client.

## What each part shows

### Part 1. The same tour on each Lisp

[`src/lisp-demos.lisp`](src/lisp-demos.lisp), the same code on all four:

1. **UDP echo on 127.0.0.1.** An echo thread on `udp-open :host "127.0.0.1"`. Unconnected: `udp-send :host :port`, `udp-receive` → `(values count host port size)`. A 306-octet echo into a 100-octet buffer → count 100, size 306. Connected (`udp-open :connect-host :connect-port`): `udp-socket-connected-p` T, `udp-send` with no address, and a stranger's datagram sent to it first is not delivered. `udp-connect` on an open socket. `:read-timeout 0.3` with nobody sending: a `handler-bind` invokes `(extend-deadline 0.3 c)` once, then declines, so `io-read-timeout` arrives after about 600 ms. `with-io-deadline 0.2` bounds the same receive. `udp-close` from another thread makes a blocked `udp-receive` return NIL (11 to 96 ms; ECL polls in 0.1 s slices).
2. **IPv6 UDP on ::1.** Same echo. ECL: IPv4 only, `udp-open :host "::1"` signals `io-unimplemented`.
3. **SO_BROADCAST.** `udp-broadcast` on a fresh socket NIL, `(setf udp-broadcast)` T and NIL read back, `udp-open :broadcast t` → T. usocket has no such option on ECL and ABCL and reads it back wrong on CCL; io-socket sets it itself.
4. **Multicast on loopback.** A receiver on `0.0.0.0` (`:reuse-address t`) joins 239.255.42.99 on interface 127.0.0.1. A second socket on 127.0.0.1 sets `udp-set-multicast :interface "127.0.0.1" :loop t :ttl 1` and sends to the group, and the receiver gets it. After `udp-leave-group` a second datagram is not delivered (`io-read-timeout` at 0.5 s). Then the same in IPv6: `::` joins ff02::4242:1 on interface 1 (lo0), the sender is on ::1. SBCL, CCL and ABCL do both; ECL only IPv4.
5. **Unix-domain sockets.** `with-unix-listener <tmp>/<lisp>-demo.sock :mode #o600`, a client thread `unix-connect`s, one line is echoed. `socket-peer-credentials` on both ends, compared with this process (`my-pid`, `id -u`, `id -g`, `id -un`, `id -gn`):
   - SBCL, CCL: `(:PID … :UID 501 :GID 20)`, the pid this Lisp reports for itself.
   - ECL on macOS: `(:UID 501 :GID 20)` (`getpeereid`, no pid).
   - ABCL: `(:USER "…" :GROUP "staff")`, names from Java's `SO_PEERCRED`.
   The socket file is gone after the body.
6. **TCP peer credentials.** `socket-peer-credentials` on both ends of a loopback TCP connection → `io-socket-error` "peer credentials: not a Unix-domain socket" on all four Lisps (the #35 fix; 0.8.0 gave `(:UID 0 :GID 0)` on macOS).
7. **What is not there, and its condition.**
   - `unix-listen … :abstract t` → `io-socket-error` "abstract socket names are Linux only" on all four. On macOS the OS check comes first; the `io-unimplemented` "abstract names need SBCL" of CCL, ECL and ABCL can only show on Linux.
   - `pipe-listen` / `pipe-connect` → `io-unimplemented` "named pipes are Windows only" on all four.
   - `socket-connect` to 127.0.0.1:9 and ::1:9 with nobody listening: `io-socket-error` code 61 (ECONNREFUSED), with the usocket condition as `io-socket-error-cause` (CCL, ABCL). On ECL the ::1 one is `io-unimplemented` "io-socket IPv6 connect on ECL".
   - `with-listener "::1"` then `socket-connect "::1"`: works on SBCL, CCL and ABCL; ECL: `io-unimplemented` "io-socket IPv6 listen on ECL".

### Part 2. Cross-Lisp matrix

[`src/matrix-peer.lisp`](src/matrix-peer.lisp) and [`python/peer.py`](python/peer.py) (stdlib, `uv run --no-project python`). Each server opens a UDP socket on 127.0.0.1 that answers `<SERVER> echoes: <datagram>`, and a Unix listener that answers one line with `<SERVER> got <line> peer <credentials>`, the credentials being what the server's `socket-peer-credentials` (Python: `LOCAL_PEERPID` + `LOCAL_PEERCRED`) says about the client. Each client sends one datagram and one Unix line that carries its own pid. Every client runs against every server, 5 × 5 without Python × Python. The driver checks each reply and that the credentials name the client (its pid where the server reports one, else the uid or user name). All 24 pairs pass: UDP, Unix and credentials.

### Part 3. The table

One row per Lisp, from what part 1 recorded, compared with the README's per-Lisp table read for macOS (IPv6 UDP and multicast, credential keys) and its Limits (refused IPv6 connect with code 61; IPv6 listen and connect, `io-unimplemented` on ECL). All four rows match.

## Issues found (fixed in 0.10.1)

- **[io-protocol#41](https://github.com/egao1980/io-protocol/issues/41).** On ECL, IPv6 signals `io-socket-error`, where the README says `io-unimplemented`. `udp-open :host "::1"` (and `"::"`) wraps the `io-unimplemented` of `%ecl-udp` into an `io-socket-error` (it is its `io-socket-error-cause`; the table shows `err>unimpl`). `socket-connect "::1"` says "::1 has no IPv4 address", because the host is filtered to IPv4 before the `io-unimplemented` check. `socket-listen "::1"` fails with a usocket `ns-host-not-found-error`. Fixed in 0.10.1: every ECL IPv6 call checks first and signals `io-unimplemented`.
- **[io-protocol#42](https://github.com/egao1980/io-protocol/issues/42).** On CCL a refused IPv6 connect gives `io-socket-error` with code NIL and cause `usocket:ns-host-not-found-error`. Over IPv4 it is code 61 and `connection-refused-error`, as on SBCL and ABCL. Fixed in 0.10.1: CCL connects in the address's own family, so ::1 gives code 61 too.

With 0.10.1 everything matches (70 checks, 0 failed): UDP, connected UDP, timeouts with `extend-deadline`, SO_BROADCAST and IPv4 multicast on all four; IPv6 UDP and multicast on SBCL, CCL and ABCL; Unix sockets and peer credentials on all four; the IPv6 cases above; all 24 matrix pairs.
