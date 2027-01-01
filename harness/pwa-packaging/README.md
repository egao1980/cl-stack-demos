# A departures board, packaged as a web application

The program of [`web-worker-pwa`](../web-worker-pwa/), a Lisp image in a web worker, described once with **[app-package-protocol](https://github.com/egao1980/app-package-protocol) 0.3.0** and written as an installable application by **[app-package-backend-pwa](https://github.com/egao1980/app-package-backend-pwa) 0.1.0**. The neighbour's page, worker and service worker are written by hand; here they are generated.

[`departures-pwa.mp4`](departures-pwa.mp4): the first visit, a start with the server stopped, and the next build taking over. The captions are added by the recording.

1. **World.** `bundle-application` runs `cl-repo bundle --target emscripten/wasm32` on the neighbour's system.
2. **Package.** The world, the icons from one PNG, the configuration, the page's script and style, the board. What the web cannot do (start at login) is a warning.
3. **The next build**, with another style and another board. Packaged twice: `package-exists`, and its `continue` restart.
4. **Refused, with nothing written:** no icon; an entry function that stripping removed from the world; a page that loads a file with no offline copy.
5. **In a browser** ([`web/check.js`](web/check.js)): Chrome has nothing against installing it. It starts from its cache, also with the server stopped and the browser restarted. Refresh is then an `HTTP-CONNECTION-ERROR` on the page, with the board still there. The next build is announced, waits until the last tab is closed, then starts.

The description is [`src/demo.lisp`](src/demo.lisp). The application's own JavaScript is [`web/page.js`](web/page.js) and [`web/wire.js`](web/wire.js), 30 lines.

## Run

```sh
MISER_DIR=~/src/miser BROWSER="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ./run.sh
```

Needs `cl-repo` 0.59.0, SBCL, Node 22, Chrome or Edge, `ffmpeg`, and a checkout of [egao1980/miser](https://github.com/egao1980/miser) (branch `cl-stack`) with its native VM, modules and WebAssembly VM built: `make wasm wasm-worker` with emsdk. The browser gets a new profile.

[`demo-output.txt`](demo-output.txt) is a run on macOS, arm64, without the lines of the compiler.

## Limits

- Tested in Chrome. The run asks the browser what speaks against installing; it does not press the button.
- The world is built in the temporary directory, because it keeps that directory's name ([cl-repository#667](https://github.com/egao1980/cl-repository/issues/667)). The run fails when the package names the build machine.
