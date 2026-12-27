# browser demo: Playwright jobs on headless Chrome

`harness-demos-browser` drives a real headless Chrome with **browser-protocol 0.5.0**. 0.2.0 (egao1980/browser-protocol#4) fixed browser-protocol#1 (stack JSON and base64), #2 (launch, CDP replies by id, `navigate` waits for the page) and #3 (`*browser-backend*` for the `NIL`-backend methods). It covers what the python-to-cl Selenium / Playwright page needs: launch a browser, go to a page and wait for it, evaluate JavaScript, take a screenshot (viewport, full page, one element), print a PDF on the paper you ask for, and close. 0.4.0 adds the `print-pdf` options (`:page-size`, `:margins`, `:landscape`, `:prefer-css-page-size`, `:print-background`, browser-protocol#5) and `screenshot :full-page` / `:selector`. 0.5.0 adds page tests, errors that say what happened to the browser, and a computer-use loop that keeps its history (sections 13 to 15).

The code is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run (macOS arm64, SBCL 2.6.11, Chrome 158), with home and temp paths replaced by `~` and `<tmp>`. It used browser-protocol 0.5.0 and doc-extract-backend-pdf 0.3.0 as published on GHCR.

## Run

```bash
cd harness/browser
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-browser")' \
  --eval '(uiop:quit (if (harness-demos-browser:run-demos) 0 1))' > demo-output.txt 2>&1
```

You need Chrome, Chromium or Edge. `find-browser-executable` checks `$CHROME_PATH`, the usual macOS and Windows install paths, and `google-chrome` / `chromium` on `PATH`. The demo needs no network: every page is a `data:` URL, and the unresolvable host is meant to fail. It takes about 10 seconds. It makes 77 checks, and `run-demos` returns `NIL` if one fails or a section stops on an error.

## Sections

1. **Chrome's JSON and base64 go through the stack (#1).** Decoding the verbatim `Page.navigate` reply gives `isDownload` → `NIL` (present). 0.1.0's private parser failed here with "bad JSON false". `null` decodes to `:null`. The private `%parse-json` / `%base64-*` are gone, and malformed JSON is a `browser-error` whose cause is the json-protocol condition.
2. **Launch.** `launch-browser`: the executable, the process, the temporary profile, the browser websocket, and the flattened page session.
3. **Replies by id (#2).** The `Target.targetCreated` events that Chrome sends before the `Target.setDiscoverTargets` reply sit in the event buffer. `eval-js` 1+1, 2+2, 3+3 give 2, 4, 6. 0.1.0 gave `NIL NIL NIL`.
4. **`navigate` waits (#2).**
   - With the default `:wait-until :load`, `readyState` is `"complete"`.
   - On a page whose image never arrives, `:domcontentloaded` returns at once (`"interactive"`), and `:load` with `:timeout 2` signals `browser-timeout` after 2 s, with the URL.
   - A `#fragment` navigation needs no load event.
   - An unresolvable host is a `browser-error` carrying Chrome's `net::ERR_NAME_NOT_RESOLVED`.

   **4b. `navigate` waits for its own document (#2, round 3).** After a `:commit` or `:domcontentloaded` navigation, that page's load event is still unread when the next `navigate` starts, and PR #4's round-2 build took it as the next page's load. Now `navigate` follows the main frame's documents (`Page.frameNavigated` and its `loaderId`):
   - `navigate(one, :commit)` then `navigate(two)` returns with `readyState` `"complete"` and title `"two"`.
   - After `navigate(three, :domcontentloaded)` and half a second, `navigate` to the page whose image never arrives signals `browser-timeout` after 2 s, with `readyState` `"interactive"`. Three's load event does not end it.
   - Six navigations, `:commit` and `:load` in turn: after each `:load` one, the title is that page's (`t1`, `t3`, `t5`).
5. **Events.** An `on-cdp-event` handler sees `console.log` from the page while `eval-js` waits for its reply. `wait-for-cdp-event` takes the buffered event first, and `:test` waits for a later one.
6. **Screenshots.** A page 1,600 CSS px tall with a 320 × 160 card. The viewport shot is 756 × 469. `:full-page t` is 741 × 1600: the page's `clientWidth` (the viewport less its scrollbar) by the page height. `:selector "#card"` is 320 × 160, and a selector with no match is a `browser-error`. The `:full-page` shot leaves the page's scrollbar as it was (`clientWidth` 741, browser-protocol#23). Both shots are saved: [`output/full-page.png`](output/full-page.png), [`output/card.png`](output/card.png).

   **6b. `print-pdf` options (0.4.0).** A two-page document (a blue band, an orange box, a page break) printed with different options. The paper is read back from each PDF with doc-extract-backend-pdf 0.3.0: page count from `extract-metadata`, size from `render-page` at 72 dpi, where a pixel is a point.

   | Options | Paper read back |
   |---------|-----------------|
   | none | Letter, 612 × 792 pt (Chrome's default) |
   | `:page-size :a4 :margins 0.5 :print-background t` | A4, 596 × 842 pt (210 × 297 mm), two pages |
   | `:page-size :a4 :landscape t` | 842 × 596 pt |
   | `:paper-width 4 :paper-height 6` | 288 × 432 pt |
   | `@page { size: A5 }`, no options | Letter: Chrome ignores the CSS size |
   | `@page { size: A5 }`, `:prefer-css-page-size t` | A5, 420 × 595 pt |

   `extract-text` finds the text of both A4 pages. `:page-size :b5` and `:margins (1 0.5)` are `browser-error`s naming what is allowed. Chrome's A4 comes back 596 pt wide (8.27 in is 595.4 pt), so the checks allow 1 pt. The demo measures a 72 dpi render; `extract-document`'s `page-info` says 595.92 pt.

   The PDFs: [`output/page.pdf`](output/page.pdf) (A4 with margins and backgrounds, two pages) and [`output/a5-from-css.pdf`](output/a5-from-css.pdf). [`../pdf-render`](../pdf-render/) section 7 renders the same document and checks its colours.
7. **`page.route`: commands from an event handler (#2, round 2).** `Fetch.enable` on every URL and a `Fetch.requestPaused` handler that sends `Fetch.continueRequest` (Playwright's `page.route("**/*", r => r.continue_())`), then `navigate` to a page with six images. The handlers nest. PR #4's first build lost replies and the load event here ("1 of 6 requests continued", then `browser-timeout`); now every reply reaches its command, all six requests continue and `navigate` returns on the load event.
8. **JavaScript values (#1, round 2).** `eval-js` maps the RemoteObject: `1 === 2` → `NIL` (PR #4's first build returned the RemoteObject, a hash-table, which is true), `undefined` → `NIL`, `null` → `:null`, a BigInt → an integer, `0/0` → `:nan`, `[1, false, null, 'x']` → `#(1 NIL :NULL "x")`. A thrown `Error` is a `browser-error` with its text, and `click` on a missing selector signals instead of returning `T`.
9. **Two threads on one browser (#2, round 2).** 25 `eval-js` calls in each of two threads on one websocket; each thread gets its own 25 answers.
10. **`connect-cdp`.** A second client on the running browser. Its `close-browser` detaches and the launched one keeps working.
11. **`close-browser`.** The process is gone and the temporary profile is removed.
12. **`with-browser` and `*browser-backend*` (#3).** `(eval-js nil …)` inside `with-browser` uses the bound backend, and the browser is closed on the way out.
13. **A page test (0.5.0, #33, #39).** A form whose button is off until something is typed. `type-text` enables it, `click-element` clicks it with the mouse (the page sees `isTrusted`), `wait-for` waits for the status text (a JavaScript expression) and for the uncaught error (a function), and `with-page-log` has the console line, the error and the request that failed with `net::ERR_UNSAFE_PORT`. A button under a cookie banner is refused: "the element is covered by `<div …>`". `wait-for` on something that never comes is a `browser-timeout`.
14. **`computer-use-loop` (0.5.0, #40).** A scripted model sends broken JSON, then a selector that matches nothing. Each comes back as an error result, and its third call types into the right field.
15. **A browser that goes away (0.5.0, #36, #38, #45).** The browser is killed under the client: `browser-disconnected` has `:exited`, the exit code and the end of the browser's log, and log-protocol has "browser started", "browser connection lost" and "browser stopped". `:browser :no-such-browser` is an error that lists what is installed.
