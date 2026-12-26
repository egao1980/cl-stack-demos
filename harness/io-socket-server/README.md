# io-socket server side: listeners, TLS accept, UDP

`harness-demos-io-socket-server` exercises the server half of **io-socket** (package `stack-io-socket`), from GHCR:

- **0.5.0**: listeners (io-protocol#19). `socket-listen`, `with-listener`, `socket-accept` to a `deadline-stream`, `close-listener` from any thread, `tls-accept`.
- **0.6.0**: UDP (io-protocol#20). `udp-open`, `with-udp-socket`, `udp-send`, `udp-receive` with the datagram's full size, `udp-connect`, `udp-close` from any thread, broadcast and multicast.
- **0.7.0**: TLS failures as io-protocol conditions ([io-protocol#27](https://github.com/egao1980/io-protocol/issues/27), fixed by [io-protocol#29](https://github.com/egao1980/io-protocol/pull/29)). A ragged EOF reads as end of file, `:strict-eof t` signals `tls-ragged-eof-error` with `continue`, a failed handshake signals `tls-handshake-error`.
- **0.14.0**: peer address ([io-protocol#82](https://github.com/egao1980/io-protocol/issues/82)). `deadline-stream-peer-host` / `deadline-stream-peer-port`; text through ip-protocol (`ip-string`).
- **0.17.0**: `wrap-tls-server` (io-protocol#104).

Everything runs on loopback with real sockets and real threads. Every thread join has a deadline. A Python peer (stdlib `socket` and `ssl`, [`python/peer.py`](python/peer.py), run with `uv run --no-project python`) talks to the Lisp side at the end. The TLS certificate is made at run time with `openssl req` through process-protocol and deleted after the run.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut. Each `[ok]` line is a check; the last line counts them.

## Run

```bash
cd harness/io-socket-server
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-io-socket-server")' \
  --eval '(harness-demos-io-socket-server:run-demos)' > demo-output.txt 2>&1
```

Needs `openssl` and `uv` on the PATH. About 10 s after the first sync. No network beyond 127.0.0.1 and ::1.

## What each demo shows

1. **An echo server.** `with-listener` on port 0, then `socket-accept` four times. Each accepted `deadline-stream` gets its own handler thread. Four client threads send three lines each and get `echo: <line>` back. The server's peer ports match the clients' local ports. After `with-listener` the listener prints as closed. An accepted connection whose client stays silent hits its `:read-timeout 0.5` (`io-read-timeout`).
2. **Accept timeouts.** `(socket-accept l :timeout 0.3)` with no client signals `io-accept-timeout`, an `io-timeout`, an io-protocol `io-error` and a `stream-error`. A client arriving at 1.0 s is taken after a `handler-bind` calls `(extend-deadline 0.5 c)` twice. `with-io-deadline 0.4` bounds an accept that has no timeout of its own.
3. **`close-listener` from another thread.** An acceptor blocked with no timeout returns NIL about 2 ms after the close (the fallback poll slice is 500 ms, so the wake did it). Three blocked acceptors all return NIL. Later accepts return NIL at once, a second close returns T, and a connection accepted before the close keeps working.
4. **`tls-accept`.** An EC P-256 self-signed certificate for `localhost` (SAN `localhost`, `127.0.0.1`, `::1`) is made with openssl. A Lisp client verifies it (the certificate as its own CA, hostname `localhost`, `:verify :required`) and does a TLS echo. Edge cases:
   - With io-socket 0.12.0, the client passes its deadline stream to cl+ssl with `:unwrap-stream-p nil`. The server completes the handshake and stays silent. `with-tls-io` preserves the `io-read-timeout` from a one-second deadline ([io-protocol#55](https://github.com/egao1980/io-protocol/issues/55)).
   - A client that closes with `:abort` (no close_notify, a "ragged" EOF): the server reads end of file, as Python's `ssl` does (`suppress_ragged_eofs=True`). `tls-stream-ragged-eof-p` is T, so it can be told from a clean close.
   - The same with `:strict-eof t` on `tls-accept`: `read-byte` signals `tls-ragged-eof-error`. It is a `tls-io-error`, an `io-socket-error`, an io-protocol `io-error` and still a `cl-stack-ssl:ssl-io-error`. A `handler-bind` invokes `continue`: the read returns end of file, and so does the next one.
   - A client that trusts another CA refuses the certificate. `tls-accept` signals `tls-handshake-error` (an `io-socket-error`) with the cl+ssl condition ("tlsv1 alert unknown ca") as `io-socket-error-cause`. The listener stays open.
   - A client that connects and never sends a ClientHello: `:handshake-timeout 0.5` gives `io-timeout` (operation `:wait`).
   - The same listener then serves a good client.
5. **IPv4 and IPv6.** The same echo round trip and close-listener wake on `127.0.0.1` (4-octet address) and `::1` (16 octets). IPv6 is skipped with the reason printed when the host cannot listen on `::1`.
6. **UDP basics.** A ping/pong between two sockets, replying to the host and port `udp-receive` returned. A 100-octet datagram into a 16-octet buffer gives count 16 and size 100. The rest is lost, and the next datagram arrives whole. `:start 4 :end 12` stores 8 octets in place. `(setf udp-broadcast)`.
7. **`udp-connect`.** `udp-send` needs no address. Only the peer's datagrams arrive: a third socket's datagram is dropped, so the next receive ends in `io-read-timeout`. A datagram that comes at 1.0 s is received after two `extend-deadline` calls. `udp-send` without an address on an unconnected socket is an `io-socket-error`. A socket connected to a closed port gets `io-socket-error` errno 61 (ECONNREFUSED) on its next receive.
8. **`udp-close` from another thread.** A receive blocked with no timeout returns NIL about 2 ms after the close, on an unconnected socket and on a connected one. Then receives return NIL, sends signal `io-socket-error`, and a second close returns T.
9. **Multicast and IPv6 UDP.** Group `239.255.42.99` joined on `127.0.0.1` and `ff02::4242:1` on interface 1, with loop on and TTL/hops 1. Each sender's datagram comes back to the member, then the member leaves the group. Each part is skipped with the reason printed if this host can't do it. Also an IPv6 datagram on `::1`, and an IPv4 socket refusing an IPv6 destination.
10. **Python cross-check.**
    - A Python TCP client, on `127.0.0.1` and `::1`, sends three lines, one of them in Cyrillic, to the Lisp echo listener.
    - A Python `ssl` client with `cafile` set to the demo certificate and `check_hostname` on verifies the Lisp `tls-accept` server (TLSv1.3) and gets its echo. Python closes without close_notify: the Lisp session reads end of file, with `tls-stream-ragged-eof-p` T.
    - A Python UDP peer exchanges datagrams with a Lisp UDP socket. Both sides cut a 100-octet datagram to 16 octets: Lisp reports size 100 > count 16, Python's `recvmsg` reports `MSG_TRUNC`.
11. **Peer address (0.14.0).** On `127.0.0.1` and `::1`, the accepted stream's `deadline-stream-peer-host` / `-port` is the client (its local port), the connected stream's is the listener; both still answer after `close`. Text form `(ip-protocol:ip-string (ip-protocol:ip-from-octets host))`, used for every address in the demo. A Unix-domain stream has NIL for both. Failure path: passing the usocket instead of the stream signals a `type-error`; a `handler-bind` invokes `store-value` with the accepted stream and gets `127.0.0.1`.
12. **`wrap-tls-server` (0.17.0).** The server side of the handshake on a stream `socket-accept` returned, so it runs in the connection's own thread ([io-protocol#104](https://github.com/egao1980/io-protocol/issues/104)). A client that never sends a ClientHello holds only its own thread, until `:handshake-timeout 1`; the next client is served meanwhile. After an `io-read-timeout` the server still writes its answer and closes with a close_notify.
