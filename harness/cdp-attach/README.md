# Attach to a running Node or browser by its port

`harness-demos-cdp-attach` shows **repl-backend-cdp 0.3.1** ([repl-backend-cdp#5](https://github.com/egao1980/repl-backend-cdp/issues/5)): `repl-connect` takes `:port` (and `:host`), so the `ws://…/<id>` URL is no longer needed.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, on the published packages.

## Run

```bash
cd harness/cdp-attach
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cdp-attach")' \
  --eval '(harness-demos-cdp-attach:run-demos)' 2>/dev/null
```

- Needs `node` on PATH, and the ports 9339 to 9341 free.
- The browser part needs Chrome, Chromium or Edge (or `CHROME_PATH`) and is skipped without one. The browser is headless, with a temporary profile and `--use-mock-keychain`.

## What it shows

1. **Node.** `node --inspect=9339` is started with some state; the demo attaches with `:port 9339`, reads the state, and stops at an error. The reason of the aborted evaluation is the bare condition, without `Aborted: ` in front.
2. **A browser.** `:port 9340` gives the first page.
3. **Refusals.** `:host` without `:port`, nobody on the port, no HTTP backend set: each `repl-connection-error` says what to do.

The inspector has no password. The host is `127.0.0.1` unless the caller names one.

Every expected value is checked; the last line counts mismatches.
