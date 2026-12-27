# Open a URL in the default browser

`harness-demos-open-url` runs `open-url` of **process-protocol 0.19.0** ([process-protocol#64](https://github.com/egao1980/process-protocol/issues/64)) without opening a browser: a child Lisp that prints its arguments takes the place of the system's program.

- `find-url-opener` names the program this system would use.
- `(open-url url)`: the URL arrives as one argument, byte for byte, `&`, `%22`, `'` and `$(…)` included.
- `file:`, `javascript:` and a Windows path are refused before anything runs; `:schemes '("mailto")` allows one more.
- A space, a quote, a line feed or a missing host is refused too. No report holds the URL.
- An opener that does not start is a `url-opener-error`; `use-value` takes another one.

Every `[ok]` line is a check; the demo exits non-zero when one fails. [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/open-url
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-open-url")' \
  --eval '(uiop:quit (if (harness-demos-open-url:run-demos) 0 1))'
```
