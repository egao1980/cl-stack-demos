# Mail: strict addr-spec check

`harness-demos-mail-addr-spec` shows **mail-protocol 0.5.0** `parse-addr-spec` / `valid-addr-spec-p` ([egao1980/mail-protocol#25](https://github.com/egao1980/mail-protocol/issues/25)): is this string one RFC 5321 Mailbox and nothing else, as JSON Schema `email` / `idn-email` asks. Domains go through [cl-stack-idna](https://github.com/egao1980/cl-stack-idna) 0.2.0 (UTS #46), address literals through [ip-protocol](https://github.com/egao1980/ip-protocol) 0.2.0. `parse-address` stays the header reader (smtplib's reading).

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published packages.

## Run

```bash
cd harness/mail-addr-spec
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mail-addr-spec")' \
  --eval '(harness-demos-mail-addr-spec:run-demos)' > demo-output.txt 2>&1
```

## What it shows

1. **Reading against checking.** The rows of mail-protocol#25: `parse-address` takes `a@[]`, `test@-iana.org`, a bare `2962`, a fullwidth `＠`; the strict check gives the JSON-Schema-Test-Suite verdict for each, and takes the quoted-pair `"\a"@iana.org`.
2. **Parts.** Local part and domain as written: a quoted local part, `[IPv6:…]` and `[192.0.2.1]` literals, a Hangul mailbox (RFC 6531, the default) that `:idn nil` refuses, the 64-octet local-part limit counted in UTF-8 octets.
3. **Failures.** `mail-address-error` with `mail-address-error-cause`: the `idna-error` (codes `:v3`, `:v2`) or `ip-parse-error` underneath, none for a name-addr. `use-value` from a `handler-bind` swaps in another address, which is checked again.

Every expected value is checked; the last line counts mismatches.
