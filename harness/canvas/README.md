# Canvas demo: live htmx views from the image

`harness-demos-canvas` is the canvas demo (H4h). It uses **canvas-protocol 0.16.0** (with `canvas-protocol/engels`), **canvas-backend-svg 0.3.0**, **rpc-backend-htmx 0.3.0** (with `rpc-backend-htmx/canvas`), **engels 0.2.1**, **html-protocol 0.1.2**, **mime-protocol 0.3.1** and **secrets-protocol 0.1.3**, all from GHCR. A canvas is a plain CL function in the running image: keyword arguments arrive as request strings and it returns a canvas-protocol tree. No page exists on disk. The image renders every request from its current state.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run (canvas-protocol 0.17.2, rpc-backend-htmx 0.12.0), on macOS arm64 with SBCL 2.6.11: what `run-demos` prints, without the compiler's and the image's messages. Section 5 shows the key chords, above ASCII too (`"ctrl+É"`, `"meta+中"`), and the refused ones. Section 9 shows the default theme as data (canvas-protocol 0.11.0). Section 12 is a sign-in form with a password field. Section 10 shows the chart kinds and grids of 0.16.0: [`charts.html`](charts.html), [`charts.png`](charts.png) and an 8-second video, [`charts.mp4`](charts.mp4). Since 0.17.2 a grid has only as many columns as fit, one on this page, so no chart is cut ([canvas-protocol#76](https://github.com/egao1980/canvas-protocol/issues/76)). The code is in [`src/charts.lisp`](src/charts.lisp). [`dashboard.html`](dashboard.html) is the frozen dashboard, and [`dashboard.png`](dashboard.png) is a headless Chrome screenshot of it. [`diagram.html`](diagram.html) is the frozen engine-SVG page from section 6, with its screenshot [`diagram.png`](diagram.png).

## Run

```bash
cd harness/canvas
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-canvas")' \
  --eval '(harness-demos-canvas:run-demos)' > demo-output.txt 2>&1
# optional: the screenshot
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --hide-scrollbars \
  --window-size=1024,1240 --screenshot="$PWD/dashboard.png" "file://$PWD/dashboard.html"
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --hide-scrollbars \
  --window-size=1024,700 --screenshot="$PWD/diagram.png" "file://$PWD/diagram.html"
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --hide-scrollbars \
  --window-size=1040,2600 --screenshot="$PWD/charts.png" "file://$PWD/charts.html"
# the video: Chrome and ffmpeg, about a minute
./record-charts.sh
```

Once the packages are installed, a run takes a few seconds. The server listens on `127.0.0.1:18467` only while the run lasts (`run-demos :port`), and `with-server` stops it at the end.

## The canvases

| Function | What it returns |
|----------|-----------------|
| `test-table &key sort` | A sortable `canvas:table` of this session's assertion counts. The header buttons `hx-get` the same canvas with `sort=` and swap `#tests`. The table has no `:page-size`, so since canvas-protocol 0.2.2 its links carry no `page=` and the canvas takes `sort` alone ([canvas-protocol#13](https://github.com/egao1980/canvas-protocol/issues/13)). |
| `test-chart &key min` | `<div id="chart">` with a bar chart of the systems that have at least `min` assertions. `coerce-form` turns a bad value into an inline `<small role="alert">` and uses the default instead. |
| `threshold-form &key min` | A `canvas:form` that `hx-post`s to `test-chart` with `hx-target="#chart"` and `outerHTML`, so a submit re-renders only the chart. |
| `timing-chart` | A line chart (log y axis) of the unkernel guest and host SBCL timings from [`../unkernel`](../unkernel). |
| `ticker stream &key n` | A `:call-stream` canvas that sends `n` `fragment-event`s named `row` over SSE. |
| `dashboard` | All of the above in `<main>`, with a `live-region` subscribed to `ticker`. |
| `grid-editor` | A 4×4 grid in a `<section>` that binds the arrow keys, Backspace and a–z (`hx-post … :keys … :sync :queue-all`). |
| `grid-key &key key` | One key press: the new grid for `#grid`, plus the status bar and a key-log line out of band (`hx-swap-oob`). An unbound chord is a 422. |
| `diagram` | The engine-generated SVG after `svg-fragment` and `strip-violations`, with the list of what was stripped. Frozen to `diagram.html`. |
| `upload-form` / `upload-images &key images` | A form with `file-input :accept "image/png,.svg" :multiple t`, and its handler. The handler runs `coerce-param :file :multiple t :max-size 4096` on what the codec decoded and lists each file with its first bytes in hex. A bad or missing file is a 422. |

The handler table (`make-htmx-handlers`) is the allowlist. Since rpc-backend-htmx 0.3.0 each entry also takes only the keys of its lambda list: `(defun dashboard () …)` is called with no arguments, and a param a canvas does not take is a 400. The theme `:engels` comes from the system `canvas-protocol/engels` (0.15.0): engels plus the `--chart-1..8` series colours.

The server needs no wrapper of its own. `make-canvas-htmx-transport` sends the brief's Content-Security-Policy on every response by default, and `(htmx-app *transport* *handlers* :token token)` gates the app. The token comes from `stack-secrets:token-urlsafe 32`. Each section that calls the app builds its own gated app and opens that app's one-time URL first (`login`). The session cookie it gets is sent with every later request and is never printed.

## What each section shows

1. **In-process client.** `htmx-client` calls the Clack app with no socket. It shows the table fragment sorted by `-tests`, the form's `hx-post` attributes, a POST of `min=400` (3 bars), and `min=lots` (the inline coercion error, then the default). It also shows the SSE ticker's three `row` events, and that `COMMON-LISP-USER::SECRET` is a 404 because it is not in the allowlist.
2. **Real HTTP.** Hunchentoot (`http-server-backend-hunchentoot`) serves the app on 127.0.0.1, and `http-backend-async` on libuv drives it. The app is behind rpc-backend-htmx's own token gate:
   - a request without the token gets a 403;
   - the one-time URL (`htmx-token-url`, `?canvas-token=<token>`) returns a 303 to the clean URL with `Set-Cookie canvas-token=<43 chars>; Path=/; HttpOnly; SameSite=Strict`, and the client's cookie jar carries the cookie from then on. The cookie holds a session secret of the app's own, not the URL token;
   - the same URL from another client gets a 403, because the URL token is spent.

   Every response carries the brief's `Content-Security-Policy`, sent by the transport. The section shows the full page (htmx-config meta, assets from `'self'`), the live region's `sse-connect` markup, `csp-violations` → `NIL`, a form POST that returns only the chart fragment, the SSE stream on the wire, and the vendored htmx 2.0.11 served from the asset route.
3. **`freeze`.** The dashboard becomes one static HTML file with the stylesheet inlined. htmx is dropped rather than disabled, and the SVG charts stay inline. Two calls give byte-identical output. The scan finds no `http:`, `https:`, `//`, `url(`, `@import`, `<script`, `<link`, `hx-` or `sse-` in it. The file is committed as `dashboard.html`.
4. **Live redefinition.** While the server runs, the demo `eval`s a new `defun test-chart` (a scatter chart with a vermillion series colour). The next HTTP request returns `data-chart="scatter"` with `color="#D55E00"`, with no restart and no reload. A symbol entry in the handler table is called through the symbol, so the image's current definition answers.
5. **A keyboard-driven grid editor** (0.2.0). The cells and the selection live in the image. `key-chord` spells each binding the way `canvas-keys.js` reports the key press (`"ctrl+Z"` → `"Ctrl+z"`), and it refuses chords that can never match (`"Shift+/"`: the browser reports `?`). The editor `<section>` gets `hx-post` with `:keys` (→ `data-canvas-keys` and `hx-trigger="canvas:key"`) and `:sync :queue-all` (→ `hx-sync="this:queue all"`), so key presses queue in order. The section is never swapped, so its queue survives every response. The server's transport is made with `make-canvas-htmx-transport :page-keys '(grid-editor)` (rpc-backend-htmx 0.2.0, [#6](https://github.com/egao1980/rpc-backend-htmx/issues/6)). A plain GET of `grid-editor` returns the whole page, and its `<head>` loads `htmx.min.js`, `htmx-ext-sse.min.js` and then `canvas-keys.js`, all from the asset prefix `/canvas-assets/`, which serves them. The same GET through a transport made without `:page-keys` returns that page without the one `canvas-keys.js` script. `dashboard`, which is not in the list, is byte-identical with and without the option. The in-process client then sends three key presses (`ArrowRight`, `ArrowDown`, `k`) the way htmx does after `canvas:key` fires: a POST with `key=<chord>`, `HX-Trigger: editor` and `HX-Target: grid`. Each response is the new grid for `#grid`, plus `<p id="status" hx-swap-oob="true">` and `<ol hx-swap-oob="beforeend:#log">`, so one response updates three panels. A chord sent by hand that the editor does not bind (`F5`) gets a 422 from `coerce-param :choice`. Last, an htmx event filter (`keydown[key=='ArrowUp']`) is refused with `canvas-csp-error`, and `csp-violations` reports `:eval-trigger` for it. The reason: htmx runs a filter through the Function constructor, which needs `'unsafe-eval'`. The CSP has no `'unsafe-eval'`, and with the page's `allowEval: false` htmx 2.0.11 would let the filter match every event.
6. **Engine-generated SVG** (0.2.0). `engine-svg` stands in for a third-party renderer. Its output has `<defs>` with a gradient, a marker and a `<symbol>`, `<use href="#…">` (one as `xlink:href`), groups with ids and transforms, a `<style>` block and `<metadata>`. It also has six things a page must not run: an `onclick`, a `<script>`, a `<foreignObject>`, an external `<use href>`, `fill="url(https://…)"` and an `hx-get`. `svg-fragment` signals `unsafe-svg` (a `canvas-csp-error`) with those six violations in document order. The `strip-violations` restart returns the cleaned tree: the ids, the camelCase names (`viewBox`, `preserveAspectRatio`, `linearGradient`, `gradientUnits`, `refX`, `markerWidth`) and `url(#stage-fill)` are kept, `xlink:href` becomes `href`, and `<style>`, `<metadata>`, comments and the namespace declarations are dropped. The cleaned tree has no CSP violations, `neutralize` leaves it unchanged, and `svg-fragment` of its own output gives the same text. The page built around it scans clean, and `freeze` writes `diagram.html`, which is byte-deterministic and has no `<script`, `on*`, `foreignObject`, `http:` or `https:`. The stripped badge `<rect>` keeps its geometry and loses only its fill, so it renders as a small black box in `diagram.png`.
7. **Uploads end to end** (0.2.0). The form holds `file-input :accept "image/png,.svg" :multiple t`, so `form` adds `enctype="multipart/form-data"`, which htmx sends as `FormData`. With rpc-backend-htmx 0.2.0 ([#5](https://github.com/egao1980/rpc-backend-htmx/issues/5)), `htmx-client` posts files the way a browser does: `htmx-request … :http-method :post :encoding :multipart`, with each file a value `(:filename F :content C :content-type T)`, sent as one raw binary part (no base64). The section prints that request body first. Its CR, LF and binary octets are shown escaped. Then four posts reach the handler `upload-images` through the token gate:
   - the 1×1 PNG named `../../chart.png` plus the engine's SVG (`pipeline.svg`, 2068 octets) under one name: the handler gets a list of two `mime-entity` parts in part order. The response lists `chart.png: image/png, 70 bytes, 89 50 4E 47 0D 0A 1A 0A …` and `pipeline.svg: image/svg+xml, 2068 bytes, 3C 3F 78 6D 6C …`. Each part's `mime-content` equals the octets sent, and `coerce-param` keeps only the last path segment of the filename;
   - a 6070-octet PNG alone: the handler gets one entity, not a list. `:max-size 4096` signals `canvas-upload-too-large`, and the transport answers 422 with `<p role="alert">images must be at most 4096 bytes</p>` (`HX-Retarget #canvas-error`);
   - an empty file input (filename `""`, no content, as a browser sends it): the codec drops the part, the handler gets `NIL`, and `:required t` gives 422 "images is required";
   - a GIF: 422, "images must be a file of type: image/png, .svg".

   Last, the decoded PNG and GIF entities go through `coerce-param` in the image under `handler-bind`. For the PNG, `canvas-upload-too-large` reports `size` 6070 and detail 4096, and `use-default` returns the default. For the GIF, a `canvas-coercion-error` with `expected :accept` takes `use-value`, and its `error-fragment` is the `<small role="alert">` that renders next to the input.

8. **Hardening** (rpc-backend-htmx 0.3.0). Everything goes through `htmx-client` on a fresh gated app, and the section prints no token or cookie value, only lengths or `<token>`.
   - **The token gate.** The table's URL without a cookie gets a 403 (the error fragment, which echoes nothing). The one-time URL `…::TEST-TABLE?sort=-tests&canvas-token=<token>` gets a 303 with an empty body. Its `Location` is the clean URL `…?sort=-tests`, so the token never stays in the address bar or reaches the canvas. It also carries `Set-Cookie canvas-token=<43 chars>; Path=/; HttpOnly; SameSite=Strict` (no `Secure` on plain http) and `Cache-Control no-store`. The cookie's value is not the bootstrap token. The clean URL with the cookie gets 200. Each of these gets 403: the one-time URL again (with or without the cookie), the clean URL without the cookie, and the clean URL with the bootstrap token as the cookie.
   - **Request keys** ([#2](https://github.com/egao1980/rpc-backend-htmx/issues/2), [#3](https://github.com/egao1980/rpc-backend-htmx/issues/3)). `htmx-handler-keys` lists each canvas's key set from its lambda list (`DASHBOARD NIL`, `TEST-TABLE (:SORT)`, …). The zero-arg `dashboard` answers 200, and so does a click on the table's first header button (`?sort=system`, no `page=`: canvas-protocol#13). `TEST-TABLE?srot=tests` (a name no keyword has) and `DASHBOARD?sort=tests` (`:sort` exists, but `dashboard` takes nothing) each get 400 `Unknown param …`.
   - **The param cap and the KEYWORD package.** With `max-params` 1000 (the default), 1000 random names get a 400 (the cap lets them through, the key set does not) and 1001 get a 413 "Too many request params". Then 10 GETs of 1000 random names each (10,000 distinct names, none of them a keyword before) all get 400. The KEYWORD package has the same number of symbols before and after those 12,001 names.
   - **CSP.** The full page and the SSE reply (`TICKER?n=2`, two `row` events) each carry `+default-csp+`. Every reply in the section (200, 303, 400, 403, 413) carries exactly one `Content-Security-Policy`, and it is that policy.

   The run also copies everything it prints and checks that neither the bootstrap token nor any session secret it was given (one per gated app: sections 1, 2, 5, 7 and 8) appears in that copy.

9. **The default theme as data** (canvas-protocol 0.11.0, [canvas-protocol#49](https://github.com/egao1980/canvas-protocol/issues/49)). The look of the default sheet is a Lisp object, `canvas:*default-theme*`, that a drawn backend can read without parsing CSS. The demo itself still serves the `:engels` theme; this section reads the default one.
   - **Tokens.** 104 typed tokens with a light and a dark value. The section prints ten of them with their kind, custom property and CSS text (`pad-button insets --pad-button 3px 12px`), then some as Lisp values (`theme-value`: radius `8`, pad-button `(3 12 3 12)`, disabled-opacity `9/20`).
   - **States and styles.** The states, weakest first, the masks, and `component-style` for a button, a hovered button, a primary button that is pressed and hovered (the variant keeps its accent), a disabled one under the pointer (`:disabled` masks `:hover`, so only the opacity is added), a focused invalid field and a selected row. The answer comes from the theme's logic-protocol program: the same question is put to `theme-style-program` with `theme-style-assumptions`, and `(:live ?state)` returns `disabled` and `normal`.
   - **Generated CSS.** `theme-token-css` is the two token rules of `canvas.css`. The committed file contains that text, and `(theme-stylesheet *default-theme*)` is the committed file byte for byte.
   - **A consumer's theme.** `derive-theme` replaces the accent (both schemes) and the radius. With that theme bound to `*canvas-theme*`, `canvas.css` and its `asset-sha256` change, and a frozen page carries `--accent:#b3261e`.
   - **JSON.** `theme-json` (23605 characters, `"format":"canvas-theme","version":1`) read back with `parse-theme-json` writes the same JSON and the same token rules.
   - **Refused.** A misspelt token signals `canvas-unknown-token` (here the `use-value` restart supplies the accent). A bad token name or value is a `type-error`. A token that would change its kind, a state the theme lacks and a document of another format are each a `canvas-theme-error`.

10. **Charts** (canvas-protocol 0.16.0, [canvas-protocol#22](https://github.com/egao1980/canvas-protocol/issues/22)). The numbers are made up and the same in every run.
   - **New kinds.** `:stacked-bar` (what was fixed goes below 0), `:box` with outliers, `:heatmap` with its colour scale. The section prints what a backend gets: `chart-stacks`, `box-summary`, `chart-color-scale`.
   - **Grids.** `make-chart-grid` puts the four charts in two columns. A second grid has `:share-y t`: both charts get the y axis from 0 to 150, so "After" is seen to be a tenth of "Before".
   - **The same charts to draw.** `chart-grid-draw-list` gives one draw list for a backend that draws pixels.
   - **Refused.** A common x axis for categories and a stack on a log scale are `invalid-chart`. With no chart backend, `chart-backend-missing` takes the restart `use-placeholder`.
11. **Chords** (canvas-protocol 0.15.0). `Mod+k` is `Meta+k` on Apple platforms and `Ctrl+k` elsewhere; a key sequence; a chord from a key event; `component-missing-options` of an image with no `:alt`.
12. **A password field** (canvas-protocol 0.17.0, [canvas-protocol#71](https://github.com/egao1980/canvas-protocol/issues/71)). `password-form` has `(canvas:text-input "password" :secret t)`, and `sign-in` handles its POST. A wrong password draws the form again with the error and the user name, and without the password. The section shows `:autocomplete :new-password` and `:one-time-code`, and what is refused: `:type` in `:attrs` and a secret textarea.

The run ends with a self-check line for sections 5–12 and the output scan (70 checks, all `T`; `header-link-no-page` checks that the header link carries no `page=`). Section 4 keeps its own check line.

## Charts as SVG files

`chart-document` of canvas-backend-svg (since 0.5.0; this section needs 0.6.0) gives a chart as one SVG file that needs no page: no stylesheet, no script, no reference to another file ([canvas-backend-svg#6](https://github.com/egao1980/canvas-backend-svg/issues/6)). One command writes the files in [`svg/`](svg/); it needs no server. The code is [`src/files.lisp`](src/files.lisp), what it prints [`svg/demo-output.txt`](svg/demo-output.txt).

```bash
cd harness/canvas
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(let ((*standard-output* (make-broadcast-stream))) (asdf:load-system :harness-demos-canvas/files))' \
  --eval '(harness-demos-canvas-files:write-files)' > svg/demo-output.txt
```

![Issues by week, stacked bars](svg/weekly.svg)

![Open items by kind and priority, horizontal stacks](svg/backlog.svg)

| File | What it shows |
|------|---------------|
| [`weekly.svg`](svg/weekly.svg) | Stacked bars, light, and dark for a reader who prefers it (one `@media` rule in the file) |
| [`weekly-light.svg`](svg/weekly-light.svg), [`weekly-dark.svg`](svg/weekly-dark.svg) | The same in one scheme, without a `<style>` |
| [`weekly-paper.svg`](svg/weekly-paper.svg) | The same with a surface, a text colour and a font from `derive-theme` |
| [`trend.svg`](svg/trend.svg) | Lines on a time axis, a series with its own colour, a title in two lines. The last date moves inwards; until 0.6.0 the edge cut it ([canvas-backend-svg#13](https://github.com/egao1980/canvas-backend-svg/issues/13)) |
| [`hours.svg`](svg/hours.svg) | A heat map: its colours are its data |
| [`hostile.svg`](svg/hostile.svg) | `<script>`, `</text></svg>`, `]]>`, a control character and other scripts as labels |
| [`downloads.svg`](svg/downloads.svg) | Horizontal bars (`:orientation :horizontal`, canvas-protocol 0.19.0, [canvas-protocol#80](https://github.com/egao1980/canvas-protocol/issues/80)), as high as the rows need. The longest name ends in `…` and has all of it as a tooltip; `:value-labels t` writes the values |
| [`change.svg`](svg/change.svg) | Two horizontal bars a category, up and down from 0, with lines at the values (`:value-lines t`) and the axis' own format |
| [`backlog.svg`](svg/backlog.svg) | Horizontal stacks with their totals |
| [`hostile-rows.svg`](svg/hostile-rows.svg) | Markup as names at the left, one of them cut, and in the format of the values |

Each file is read back with an XML parser, and a second call gives the same text. `chart-draw-list` gives `backlog.svg`'s chart to a backend that draws pixels, and a chart backend that does not name `:horizontal-bars` in `chart-backend-capabilities` refuses it. Refused: a colour that is none (`invalid-chart`), a scheme that is none (`type-error`), a horizontal line chart (`invalid-chart`), a misspelt theme token (`canvas-unknown-token`, answered with the `use-value` restart).

## Rough edges found

- Fixed in canvas-protocol 0.2.2: a sortable `canvas:table` put `page=1` in its header links even with no `:page-size`, so under rpc-backend-htmx 0.3.0 a table canvas that took only `&key sort` answered 400 "Unknown param page" on the first header click, and `test-table` took `page` only for that. Its links now carry `sort` alone and `test-table` is `(&key sort)` ([canvas-protocol#13](https://github.com/egao1980/canvas-protocol/issues/13)).
- Fixed in rpc-backend-htmx 0.3.0: a canvas with no parameters answered 500 "invalid number of arguments: 2", so the demo declared `(&key)` ([#3](https://github.com/egao1980/rpc-backend-htmx/issues/3)). Request names were interned as keywords ([#2](https://github.com/egao1980/rpc-backend-htmx/issues/2)). There was no CSP header or token gate, so the demo wrapped the app in about 20 lines of its own ([#4](https://github.com/egao1980/rpc-backend-htmx/issues/4)). The `(&key)` and the wrapper are gone, and section 8 shows all three fixes.
- Long bar-chart category labels overlap ("canvas-backend-svg" and "compute-backend-unkernel" in the screenshot). ([canvas-backend-svg#2](https://github.com/egao1980/canvas-backend-svg/issues/2))
- Fixed in canvas-protocol 0.15.0: there was no `:engels` theme, so the demo combined `engels:css` and `canvas:chart-css` itself ([canvas-protocol#5](https://github.com/egao1980/canvas-protocol/issues/5)).
- Fixed in rpc-backend-htmx 0.2.0: no page the transport served could load `canvas-keys.js` ([#6](https://github.com/egao1980/rpc-backend-htmx/issues/6)), and a binary upload POSTed through the app was a 400 "Invalid UTF-8 in multipart body" ([#5](https://github.com/egao1980/rpc-backend-htmx/issues/5)). Sections 5 and 7 now show both through the app.
