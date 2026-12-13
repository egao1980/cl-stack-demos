# Canvas CSP demo: `<style>` and CSP Level 3 style-src

`harness-demos-canvas-csp` shows canvas-protocol **0.8.0** ([canvas-protocol#8](https://github.com/egao1980/canvas-protocol/issues/8), [#30](https://github.com/egao1980/canvas-protocol/issues/30)) from GHCR, checked against headless Chrome through browser-protocol 0.4.0.

Engine SVG (Verovio, for one) carries a `<style>` the drawing needs: `path{stroke:currentColor}` draws the staff lines. Under `style-src 'self'` the browser drops it silently. Before 0.7.0, `csp-violations` did not see it.

## Run

```bash
cd harness/canvas-csp
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-canvas-csp")' \
  --eval '(harness-demos-canvas-csp:run-demos)'
```

[`demo-output.txt`](demo-output.txt) is the last run (compile output dropped). Without Chrome, section 6 says it skipped.

## Sections

1. `csp-violations` reports the engine's `<style>` as `:inline-style-element` under the default `+canvas-csp+` (`script-src 'self'; style-src 'self'`).
2. `page` refuses it: `canvas-csp-error` with the violation. A handler picks the `strip-violations` restart; the page goes on without the `<style>` (and a browser would then draw no staff lines).
3. The server's policy has a nonce: `(page tree :csp policy)` keeps `<style nonce=…>`. No nonce, or a wrong one, is still reported.
4. A `'sha256-…'` hash of the CSS also lets it through; one extra space in the CSS and it is reported again.
5. CSP Level 3 rules: `'unsafe-inline'` is ignored next to a nonce; a hashed `style=` attribute needs `'unsafe-hashes'`; `style-src-elem` covers elements only, attributes fall back to `style-src`; with two policies both must allow.
6. Each case from 1–5 loaded in headless Chrome under its policy (`<meta http-equiv>`), with `securitypolicyviolation` events collected: 12 of 12 agree with `csp-violations`.
7. 0.8.0: `(el :style nil css)` signals `canvas-csp-error` (`:inline-style-element`) at construction, as `style=` does. Bound `*canvas-csp*` (the server's policy, with a nonce) lets `(el :style '(:nonce …) css)` through; `csp-violations` and `page` default to it. A wrong nonce is still refused.

The protocol's own test suite has 31 frozen Chrome cases (`tests/fixtures/csp-style`), all agreeing.
