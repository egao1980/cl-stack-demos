# DNS demo: the OS resolver (dns-backend-system)

`harness-demos-dns-system` shows **dns-backend-system 0.2.0** ([dns-protocol#2](https://github.com/egao1980/dns-protocol/issues/2), [dns-backend-system#3](https://github.com/egao1980/dns-backend-system/issues/3)) behind dns-protocol's `resolve`, from GHCR. It asks this machine's resolver the way `getent hosts` or Python's `socket.getaddrinfo` do: `/etc/hosts`, mDNS, VPN split DNS and the OS search list all apply.

[`demo-output.txt`](demo-output.txt) is the last run (macOS, SBCL), from the version line on; [`demo-output-abcl.txt`](demo-output-abcl.txt) the same on ABCL 1.9.2 (JNDI, TTL 0). Each `[ok]` line is a check; the last line counts them.

## Run

```bash
cd harness/dns-system
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-dns-system")' \
  --eval '(harness-demos-dns-system:run-demos)' > demo-output.txt 2>&1
```

ABCL: `cl-repo run -- ros -L abcl-bin run -- --eval '(require "asdf")' --eval '(asdf:load-system "harness-demos-dns-system")' --eval '(harness-demos-dns-system:run-demos)' --eval '(ext:exit)'`.

Sections 3 and 9 need a network; without one it prints the condition and goes on. The rest is offline.

## What each section shows

1. **Loading sets `*dns-resolver*`** to a `system-resolver` when it is NIL. `resolver-candidate-names` is the name alone: the OS applies its own search list.
2. **A and AAAA through getaddrinfo.** `localhost` gives `127.0.0.1` and `::1`, TTL 0. `resolve-addresses` puts A first. `query` with id 4242 gets a synthesized response with the same id, RA set.
3. **Other types through `res_nquery`** (per-call `res_state`), decoded by `decode-message`: `gmail.com` MX, `example.com` TXT and SOA with the TTLs from the wire.
4. **NXDOMAIN.** `nonexistent.invalid` signals `dns-name-error`. A `handler-bind` sees `use-value` and `retry` and invokes `(use-value '())`: `resolve` returns NIL.
5. **A timeout, with `retry`.** A subclass of `system-resolver` specializes the seam `system-lookup-records`: the first call says `:again` (`dns-timeout`), the handler invokes `retry`, the second call answers.
6. **SERVFAIL and the cache.** Status `:failure` signals `dns-server-failure`. With `:cache t`, two resolves of `localhost` still make two getaddrinfo calls: TTL 0 is never kept.
7. **`native-status`**: `h_errno` and `DNS_STATUS` codes to status keywords; an unknown code is `:failure`.
8. **Threads.** Eight `concurrency-protocol` threads resolve `localhost` ten times each, all answered.
9. **Every record type (0.2.0).** `cloudflare.com` HTTPS (an `https-record` with alpn and hints), `google.com` CAA (no class in dns-protocol: a `generic-record` whose `\# 15 …` text reads back through `parse-record-text`), an XMPP SRV, a CNAME and NS. On ABCL, JNDI is asked by type code: its text goes to `make-record :text`, its `byte[]` RDATA (CAA, HTTPS) to `make-record :rdata` (dns-protocol 0.13.0). Before 0.2.0, ABCL gave a server failure for HTTPS and CAA.

## Limits

Linux and Windows code in dns-backend-system is written but has not run yet; this demo has run on macOS only.
