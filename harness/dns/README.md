# DNS demo: dns-protocol and dns-backend-stub against a loopback zone

`harness-demos-dns` is a tour of **dns-protocol** (0.2.0 onward; sections 13 and 14 need 0.5.0) (records, wire codec, conditions, `resolve`) and **dns-backend-stub 0.1.1** (the pure-Lisp stub resolver), both from GHCR ([cl-stack#588](https://github.com/egao1980/cl-stack/issues/588)).

There is no internet in it. The demo runs its own authoritative server for a fake zone `demo.test`, written with dns-protocol's own codec and io-socket ([`src/server.lisp`](src/server.lisp)): UDP and TCP on one port of 127.0.0.1, one thread each. Seven copies run at once, each in a mode: `ns1` and `ns2` answer normally, `drop` drops every query, `servfail` and `refused` answer with those codes, `noedns` answers FORMERR to any query with an OPT record, `spoof` sends a forged wrong-id answer and garbage before the real one. Every query a server sees is logged, and the demo prints the log after each step, so you can see which server got what, over which transport, with or without EDNS.

The resolvers are built with an explicit nameserver list and configuration (`make-resolver-config`), so nothing comes from this machine's `/etc/resolv.conf`.

dnspython (`uv run --no-project --with dnspython`, script [`python/dnspy.py`](python/dnspy.py)) is the cross-check: it resolves the same questions through the same server, decodes the octets dns-protocol encoded, and builds a query for dns-protocol to decode.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on (the cl-repo sync and compile output before it is cut). Each `[ok]` line is a check; `[known bug ...]` lines show a filed bug still happening. The last lines count both.

## Run

```bash
cd harness/dns
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-dns")' \
  --eval '(harness-demos-dns:run-demos)' > demo-output.txt 2>&1
```

Needs SBCL (io-socket UDP is SBCL only), `cl-repo` and `uv`. About 10 s after the first sync. No network beyond 127.0.0.1.

## What each section shows

1. **The zone.** SOA, two NS, two MX, three TXT (one with two strings, one with `"` and `\`), A and AAAA, A-only and AAAA-only names, a two-hop CNAME chain (`www → web → host`), a CNAME to a missing name, three SRV, PTR for an IPv4 and an IPv6 address, two names under `lan.demo.test` for the search list, and `big.demo.test` with 100 A records.
2. **Every record type through `resolve`.** A, AAAA, MX, TXT, SRV, CNAME, PTR, NS, SOA, each with `record-text` and its typed slots (`record-address` is an ip-protocol address, `mx-preference`, `txt-strings` / `txt-text`, `srv-port`, `soa-serial`, ...). `www.demo.test` A follows both CNAMEs; the answer section with the chain is printed. Types work as `:mx`, `"MX"` or `15`. Then dnspython resolves 13 questions through the same server (including the 100-record name, an NXDOMAIN and a no-answer), and the rdata text matches `resolve` on every one.
3. **`resolve-addresses` and `reverse-lookup`.** A then AAAA, `:family :ipv4` / `:ipv6`, through the CNAME chain; a name with only one family skips the other's no-answer; a name with neither signals `dns-no-answer`. `reverse-name` for IPv4 and IPv6 (ip6.arpa nibbles), PTR lookups for both, and an NXDOMAIN for an address with no PTR.
4. **NXDOMAIN and no-answer, with restarts.** `dns-name-error` with its name, type, rcode and the SOA from the response; `dns-no-answer`; a CNAME to a missing name. A `handler-bind` sees `use-value` and `retry` offered and invokes `(use-value '())`. Another invokes `use-value` on `dns-no-answer` with an RFC 5321 implicit MX. A third adds the missing name to the zone and invokes `retry`: the log shows the NXDOMAIN query and the answered retry. Bad input (`a..b`, type `"BOGUS"`, a 64-octet label) signals `dns-syntax-error` and sends nothing.
5. **Truncation and TCP.** The 100-record answer is 1,642 octets, over the 1,232 advertised, so the server sets TC and the resolver asks again over TCP. `:use-tcp t` (resolv.conf `use-vc`) goes straight to TCP. `query` with `(make-query ... :udp-size 4096)` gets it in one UDP answer, and with `:edns nil` it is cut at 512. Through `resolve`, the resolver's own `:udp-size 4096` gives one UDP answer and `:edns nil` cuts it at 512, then TCP (fixed, see below).
6. **Dropped queries.** `:timeout 0.3 :attempts 2` against `drop` signals `dns-timeout` after two tries (0.6 s). `:lifetime 0.5` bounds a query that would otherwise take 15 s. `(drop ns1)` gets ns1's answer after one 0.3 s try. A handler brings the server back and invokes `retry` on `dns-timeout`; another invokes `use-value` with a last-known record. A closed port before ns1 is skipped at once (ICMP port unreachable on the connected UDP socket); only closed ports give `dns-no-nameservers` with each server's `io-socket-error`.
7. **SERVFAIL and REFUSED.** `(servfail refused ns1)`: one query each, then ns1's answer. `servfail` alone with `:attempts 3` is asked once (a server that answered SERVFAIL is not asked again) and `resolve` signals `dns-server-failure` with the response kept. `refused` alone gives `dns-refused`.
8. **EDNS rejection.** `noedns` answers FORMERR without an OPT record; the resolver asks once more without EDNS and gets the answer.
9. **Search list and ndots.** `resolver-candidate-names` for names with 0 to 2 dots, ndots 1 and 3, and a final dot. The logs show `printer` found under the first search domain, `host` after one NXDOMAIN, `mail.demo.test` tried as is first with ndots 1 but last with ndots 3, `:search nil`, and an NXDOMAIN on every candidate naming what was asked. Then `parse-resolv-conf` on a resolv.conf text (a link-local server with a zone index is skipped, a final dot is trimmed), and `make-stub-resolver` over that file through `*resolv-conf-path*`.
10. **Spoofing.** `spoof` sends, for each query, a forged answer (203.0.113.66) with the wrong id, 9 octets of garbage, then the real answer: `resolve` returns the real one. With only the forged reply, the query times out: a wrong-id reply is never taken.
11. **rotate.** 20 queries over `(ns1 ns2)`: all go to ns1 without `:rotate`, 10 and 10 with it.
12. **Wire octets.** `(make-query "demo.test" :mx :id 4660)` and the server's reply as hex dumps. `decode-message` then `encode-message` gives the same octets back. `message-text` of both is compared line by line with dnspython's `from_wire(...).to_text()`: identical. The other way, dnspython's `make_query` for an SRV is decoded by dns-protocol to the same text and re-encoded to the same octets. Four malformed messages (cut short, a header claiming 1,000 answers, a compression pointer to itself, a trailing octet) signal `dns-format-error` with the offset.
13. **A record type in one form (dns-protocol 0.5.0).** [`src/v05.lisp`](src/v05.lisp) defines URI (RFC 7553, type 256) with `define-record-type`: three fields, no hand-written codec. `make-record 256` builds one, it round-trips through the wire, and dnspython reads our octets as the same URI rdata. Five records whose values do not fit (SRV port 70000, MX preference -1, an IPv6 address in an A record, an empty TXT, a URI without its target) each signal `dns-syntax-error` naming the record and the field; nothing is cut to width.
14. **Privacy downgrades decided by one policy (0.5.0).** A small `server-resolver` transport over the zone servers simulates a certificate that fails for one server. Strict mode skips it and asks the next; with every certificate failing, `dns-no-nameservers` carries the refusal (`dns-no-nameservers-refusals`, rule `strict-privacy`, printed with `policy-explain`) and a handler answers with `use-value`. Opportunistic mode asks the same server unauthenticated: the `dns-privacy-downgrade` warning carries the permit (rule `opportunistic-unauthenticated`). With every server dead the plain fallback resolver answers (`opportunistic-cleartext`); after `(setf (resolver-privacy r) :strict)` the same resolver refuses the fallback at query time and sends nothing in clear.
15. **Live queries.** dns-backend-stub's `tests/live-test.lisp` resolves real names through `/etc/resolv.conf` only when `DNS_LIVE_TESTS=1` is set. This demo does not run it.

## Issues found

- **[egao1980/dns-backend-stub#3](https://github.com/egao1980/dns-backend-stub/issues/3)** (fixed in dns-protocol 0.2.0 + dns-backend-stub 0.1.1). `resolve` ignored the stub resolver's `:edns nil` and `:udp-size`: every query got dns-protocol's OPT 1232. Now `resolve` asks the backend for its query (`resolver-make-query`), so `:udp-size 4096` gets the 1,642-octet answer in one UDP reply and `:edns nil` sends no OPT record (sections 5 and 8).
- **[egao1980/dns-backend-stub#4](https://github.com/egao1980/dns-backend-stub/issues/4)** (fixed in dns-backend-stub 0.1.1). `make-stub-resolver` without `:config` could not clear the file's `search`, `rotate` or `use-vc` with an explicit NIL. Now `:search nil` and `:rotate nil` win (section 9).

- **[egao1980/dns-protocol#24](https://github.com/egao1980/dns-protocol/issues/24)** (found in sections 13 and 14). The policy explanation names a server by its print form (`#<ZONE-SERVER …>`), an encoder message prints the address object, and a refused cleartext fallback after timeouts reaches the caller as a plain `dns-timeout` without the refusal.

Everything else matched: all 13 dnspython answers, both wire texts, the round trips, and every timeout, failover, truncation, spoofing and search-list check.
