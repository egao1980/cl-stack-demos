# Private DNS demo: DNS over HTTPS and DNS over TLS on loopback

`harness-demos-private-dns` is a tour of **dns-backend-doh 0.1.0** (RFC 8484; section 13 needs 0.3.0 with dns-protocol 0.11.0) and **dns-backend-dot 0.1.0** (RFC 7858) on **dns-protocol 0.3.0** (`server-resolver`, padding, privacy modes) and **http-backend-async 0.5.0**, all from GHCR ([dns-protocol#3](https://github.com/egao1980/dns-protocol/issues/3), [PR #5](https://github.com/egao1980/dns-protocol/pull/5)).

There is no internet in it. The demo makes its own PKI at run time with crypto-protocol (a demo CA, a `dns.test` server certificate, a client certificate, and a rogue CA with its own `dns.test` certificate), then runs on 127.0.0.1 ([`src/servers.lisp`](src/servers.lisp)):

- **DoH:** an http-server-protocol 0.7.0 router on Hunchentoot 0.6.0 with TLS from the demo CA: `/dns-query` (open), `/private/dns-query` (wants `Authorization: Bearer …`, else 401), `/not-dns` (answers HTML). A second Hunchentoot listener asks for a client certificate without requiring one (`:ssl-client-verify :optional`) and has `/mtls/dns-query` with `:client-cert :required`; a third demands one on the whole listener (`:ssl-client-ca` alone). One more router on the HTTP/2 backend 0.6.0 (also with an optional client certificate and `/mtls/dns-query`), and one with the rogue certificate.
- **DoT:** io-socket `tls-accept` with two-octet frames. Variants: normal, one that holds 3 queries and answers them newest first, one that never answers, one that closes after each answer, one with the rogue certificate.
- **Plain DNS:** a UDP listener, the cleartext fallback for opportunistic mode and a trap: in strict mode it must see nothing. The demo also tries 127.0.0.1:53; on this Mac it could not bind it, and says so.

All servers answer from one fake zone `corp.test`, pad answers to 468-octet blocks, and log every query they see (transport, method, path, size on the wire, padding, id, connection, which token). The demo prints the log after each step.

dnspython (`uv run --with "dnspython[doh]" --with h2`, script [`python/privdns.py`](python/privdns.py)) is the cross-check: its DoH (HTTP/1.1 and HTTP/2) and DoT clients query the same servers, its padded query sizes are compared with ours, and our DoT client queries a small dnspython DoT server.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on (the cl-repo sync and compile output before it is cut). Ports change per run. Each `[ok]` line is a check; `[known bug ...]` lines show a filed bug still happening. The last lines count both.

## Run

```bash
cd harness/private-dns
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-private-dns")' \
  --eval '(harness-demos-private-dns:run-demos)' > demo-output.txt 2>&1
```

Needs SBCL, `cl-repo`, `uv` and the `openssl` CLI (one pin cross-check). About 20 s after the first sync. No network beyond 127.0.0.1.

## What each section shows

1. **PKI and servers.** The certificates, `spki-pin` of the server certificate equal to the openssl CLI pipeline (`x509 -pubkey | pkey -pubin -outform der | dgst -sha256 -binary | base64`), the same pin from both backends, the server list.
2. **A private DoH resolver.** `make-doh-resolver` with the URL host `dns.test`, a bootstrap address (`:addresses ("127.0.0.1")`, so `dns.test` is never looked up), `:token` and `:pins`. A, AAAA, a CNAME, MX, TXT, NXDOMAIN as `dns-name-error`. The server log: every query POSTed with id 0 (RFC 8484 §4.1) and 128 octets, every request with the token, `application/dns-message`, one keep-alive connection. `resolver-query` with id 4242 gets 4242 back.
3. **POST and GET.** `:method :get` sends `?dns=<base64url>`; an RFC 8484 URI template `{?dns}` with a per-server `:method :get`; the same 128-octet query both ways.
4. **HTTP/1.1 and HTTP/2.** `:http-version :auto` against Hunchentoot: HTTP/1.1, three requests on one connection. Against the HTTP/2 backend: h2 by ALPN, three streams on one connection; `:http/2` forced with the token route. POST over HTTP/2 is answered: the HTTP/2 server backend reads request bodies since 0.6.0 ([http-server-protocol#41](https://github.com/egao1980/http-server-protocol/issues/41), fixed).
5. **401 without the token.** A `dns-exchange-failed` notice with the `dns-http-error` (status 401) and the restarts offered (`try-next-server`, `retry-exchange`, `use-value`, `retry`), then `dns-no-nameservers`. A handler that adds the token (`(setf resolver-servers)`) and invokes `retry`: the log shows the request without and then with the token. A handler that invokes `try-next-server` to move from the token route to the open one. A handler that invokes `use-value` with a last-known record. A route answering `text/html`: `dns-http-error` naming the content type.
6. **Mutual TLS per route.** On Hunchentoot and on the HTTP/2 backend, one listener with `:ssl-client-verify :optional`: without `:certificate` the open route answers and `/mtls/dns-query` answers HTTP 403 (`application/problem+json`, a `dns-http-error`), and the DNS app sees no request; with `:certificate client.pem :key client-key.pem` it answers and the app's log shows `client cert verified` (`client-cert-verified-p` on the env). Then the whole-listener mode: without a certificate the handshake fails (`dns-tls-error`, OpenSSL "tlsv13 alert certificate required"), with one it answers ([http-server-protocol#42](https://github.com/egao1980/http-server-protocol/issues/42), fixed in 0.7.0).
7. **Wrong pin, wrong host name, untrusted CA.** DoH and DoT: `dns-tls-pin-error` naming the server's real pin, `dns-tls-authentication-error` for `wrong.test` dialled at the right server, and for the rogue CA; the server sees nothing in each case. Two pins (a backup key plus the current one) pass.
8. **Padding.** For four names: the unpadded and padded query sizes (42 → 128, 47 → 128, 81 → 128, 150 → 256), the same as dnspython's `make_query(…, pad=128)`. On the wire over DoH and DoT every query is 128 or 256 octets; with `:padding nil` the bare sizes and no padding option.
9. **DoT.** A, AAAA, MX and NXDOMAIN on one TLS connection. `query-pipelined` sends three queries before reading; the server answers newest first and the responses come back matched by id, in order. 8 threads share one connection. A server that closes after each answer: each next query redials once, no error.
10. **Failover.** DoH: a closed port first, a `dns-exchange-failed` notice, the live server answers at once. DoT: a server that never answers (`:timeout 1`), a `dns-timeout` notice, the live one answers after 1.0 s.
11. **Privacy.** The plain listeners saw 0 queries during sections 2-10 (all strict). Strict mode refuses a `:fallback` when the resolver is made. Strict against the rogue server: `dns-no-nameservers`, and nothing reaches the rogue or the plain listener. `:privacy :opportunistic` against the rogue server: a `dns-privacy-downgrade` warning of kind `:unauthenticated`, then the answer over HTTPS. Opportunistic with every DoH server dead and a dns-backend-stub `:fallback`: a `:cleartext` warning, and the plain listener logs that one 47-octet unpadded UDP query. The same for DoT. An unhandled downgrade warning is printed as a `WARNING:` line.
12. **dnspython.** dnspython 2.9.2 (httpx2, h2) DoH over HTTP/1.1 POST and GET and HTTP/2 GET, and DoT, for A, AAAA, MX and an NXDOMAIN: the same answers as ours, every query 128 octets on the wire. (dnspython sends a random id over DoH; ours sends 0.) dnspython's POST over HTTP/2 is answered too (#41 fixed). Our DoT client against a dnspython DoT server: two padded queries on one connection.
13. **Designated resolvers over DoH (dns-backend-doh 0.3.0, RFC 9462, [dns-backend-doh#7](https://github.com/egao1980/dns-backend-doh/issues/7)).** [`src/ddr.lisp`](src/ddr.lisp): a stand-in plain resolver answers `_dns.resolver.arpa` SVCB with `dns.test`, the open route's port, dohpath `/dns-query{?dns}` and hint 127.0.0.1. `discover-designated-resolvers` gives one verified DoH designation; `make-designated-resolver` on it, asked for `:privacy :opportunistic`, still gives a `:strict` `doh-resolver` whose certificate must list 127.0.0.1, and the query goes over DoH. `make-ddr-resolver` asks the plain resolver once, then sends the query over DoH. Known as 192.0.2.1, the plain resolver's IP is not in `server.pem`: `dns-tls-authentication-error` ("certificate does not list 192.0.2.1"), the DoH server sees nothing, and a handler answers through `use-value`. Under `:opportunistic` a private plain resolver (192.168.1.1) gives a resolver that dials 192.168.1.1 only.
14. **Live queries.** Both backends' `tests/live-test.lisp` query Cloudflare and Quad9 (DoH POST and GET, DoT) only when `DNS_LIVE_TESTS=1` is set. This demo does not run them.

## Issues found

- **[egao1980/http-server-protocol#41](https://github.com/egao1980/http-server-protocol/issues/41)** (fixed in http-server-backend-http2 0.6.0 with http2 2.1.18). The HTTP/2 server backend put its stream object in `:raw-body`, so POST bodies could not be read (HTTP 500). Now our POST and dnspython's are answered.
- **[egao1980/http-server-protocol#42](https://github.com/egao1980/http-server-protocol/issues/42)** (fixed in http-server-protocol 0.7.0). Per-route mutual TLS: `:ssl-client-verify :optional` on the listener, `:client-cert :required` on the route, the peer certificate in the env. Section 6 runs it on Hunchentoot and HTTP/2.

- **[egao1980/http-backend-async#179](https://github.com/egao1980/http-backend-async/issues/179)** (open). A client with `:decompress t` prints a `WARNING` that the snappy Content-Encoding backend is not loaded; it shows once in `demo-output.txt`.

Everything else matched: pins with the openssl CLI, padded sizes with dnspython, dnspython's answers over DoH and DoT, and every refusal, failover, reuse, pipelining and privacy check.
