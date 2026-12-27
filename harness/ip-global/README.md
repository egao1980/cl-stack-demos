# May this service connect to that address?

A service that fetches URLs its users give it must not be sent to a machine of its own network (server-side request forgery). `harness-demos-ip-global` puts 15 addresses through `ip-global-p` of **ip-protocol 0.4.0** ([ip-protocol#9](https://github.com/egao1980/ip-protocol/issues/9)), next to the short list of private IPv4 networks people often write by hand.

- The hand-written list misses the IPv6 forms that carry a private IPv4 address: NAT64, 6to4, Teredo, IPv4-compatible.
- `ip-global-p` follows IANA's special-purpose registries. The public web server behind NAT64 is still allowed.
- Check the address the connection really goes to. A name can resolve to something else the next time.

## Run

```sh
cd harness/ip-global
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-ip-global")' \
  --eval '(harness-demos-ip-global:run-demos)'
```

No network. See [captured output](demo-output.txt).
