# ui-wire demo: a run and a view over the wire

`harness-demos-ui-wire` runs **ui-wire 0.15.0** (slice UW) from GHCR. A tea order runs on the `ui-protocol/headless` backend behind a wire endpoint. Its views know it only through a channel of JSON texts, and the demo prints those texts. Everything runs in one process, with no display and no network but a socket on 127.0.0.1 in section 11. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UW contract".

Every value and JSON text printed comes from the run or the view. The self-checks compare them with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows x64, SBCL 2.6.11, the published ui-wire 0.15.0 with ui-protocol 0.29.0), from the version line on and without the log lines of the HTTP server.

## Run

```bash
cd harness/ui-wire
cl-repo sync
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-wire)' \
  --eval '(uiop:quit (if (harness-demos-ui-wire:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows (with `ros +Q run --` in the place of `sbcl` when only Roswell has one). The exit status is 1 when a self-check fails or a section stops on an error.

## What each section shows

The program is a window with a name field, the buttons "Add a cup", "Ring the bell" and "Clear", and the number of cups. Two offline rules say that a click on the bell is dropped and a click on Clear is blocked while a view is away; anything else is queued.

In the output `view:` and `run :` are the texts each end sent, `LOST:` a text that did not arrive. Texts over 420 characters are cut in the middle. The demo sees them through `tap`, its own `wire-channel` subclass: four methods that stand before a memory channel.

1. **Hello, welcome, the tree.** `hello`, `welcome`, the `tree` frame with its `keys` and `rules`, and the `ack`. The view builds its tree from the frame, and it equals the run's. Then one click: `events`, `results`, the `ops` frame, `ack`.
2. **An event answered at most once across a broken link.** The view sends a click and the channel closes before the answer is back. The program has handled it; the view has no result.
   - On its return the view sends the event again under id 1 and gets the first result, `applied`. There is still one cup.
   - The view has acknowledged result 1. Sent once more, the event is answered `refused acked`.
3. **A missed frame and a resync.** The frame of commit 2 is lost. The frame of commit 3 says `"from":2`, which does not fit a view at commit 1, so the view sends `resync` from 1 and ends on the run's commit with the run's tree.
4. **An offline view replays its outbox.** While the link is down two events are queued, one is dropped and one is blocked, by the rules table the view was sent. The program names the order meanwhile. On return the click is applied, and the typed name is refused `stale` with the run's text and the current value, which the view then shows.
5. **Peers from data files and raw JSON lines.**
   - Three of the 52 published conformance scripts, played with `run-conformance-script`, and the twelve gallery sessions, scripts with the whole vocabulary (0.8.0). Two are of ui-layout's gallery (0.11.0), so the demo loads `ui-layout/gallery`.
   - A peer that is only lines of JSON over `make-stream-channel`: hello, ping, two events, a type the wire does not have and a line that is no JSON. The last two are answered with `error` and the connection goes on. Its lines end without a `bye`, so the view is away; a second session with `commit` and `run` gets the ops it missed.
6. **Failure paths: a refused view.** `wire-view-pump` signals `wire-refused`.
   - A view that speaks only major 9: reason `:version`. `use-value` gives it major 1. The run closed the channel with its refusal, so the view waits (`:away`) and says the new hello on the next channel, where it attaches.
   - A run made with `:view-access :none`, and a view that asks for the id `:display`: reason `:denied`. `continue` leaves the view detached.
7. **A password goes to the program and to no view** (0.5.0, [ui-protocol#65](https://github.com/egao1980/ui-protocol/issues/65)). Ada types into a field marked `:a11y (:secret t)`; the program has the value. Bo joins and sees an empty field, also after the program sets another password. Clearing the field reaches both. The demo searches every text the run sent.
8. **A secret container covers everything in it** (0.6.0, [ui-protocol#77](https://github.com/egao1980/ui-protocol/issues/77)). A card with a recovery code sits in a panel, and the program marks the panel. The frame clears the code and the card's title in Ada's view, and Bo, who joins later, never gets them. When the mark goes, both are told again.
9. **The view end pairs** (0.7.0, [ui-wire#14](https://github.com/egao1980/ui-wire/issues/14)). A run with a credential store issues a code, and a view made with `:pairing` says it.
   - Failure paths: a code that is no string signals `wire-credential-error`, and `use-value` gives another; a code the run never issued, and a spent one, are refused with the reason `:pairing`.
   - The right code pairs. The link drops, and the view comes back with the credential of its welcome, not with the code.
   - The credential is revoked: the session ends with the detach reason `:revoked`, and a new view with the kept token is refused `:revoked`.
   - Codes and credentials are masked in what is printed (`<the code>`, `<the credential>`): the output is kept in this repository. The wire carries them as they are.
10. **Classes, assets and the source of a drop** (0.9.0, wire 1.2, [ui-wire#4](https://github.com/egao1980/ui-wire/issues/4)). A shelf with a picture and a tile, a class of the program's own.
   - Failure paths: an asset URL with a key in its query and a server path signal `wire-asset-error`, which does not repeat the URL; `continue` leaves the asset out. The view has no URL for it and no message to ask with.
   - The view says which classes it knows, and the frame tells it that a tile is a stack.
   - A drop says which node was dragged, so the run refuses the one of the tile on itself.
   - A view of wire 1.1 beside it gets none of the three keys and sends none.
11. **What a peer may hold on to** (0.10.0, [ui-wire#7](https://github.com/egao1980/ui-wire/issues/7), [ui-wire#8](https://github.com/egao1980/ui-wire/issues/8), [ui-wire#10](https://github.com/egao1980/ui-wire/issues/10)). The wire over a WebSocket, with limits made small to be seen.
   - Failure path: a refused dial signals `wire-dial-error` with the status and the text of the server, here 403 for a foreign origin.
   - `:max-handshakes`: two sockets that say nothing are taken, the third gets a 503. `:hello-timeout`: after a second the two are closed.
   - `:max-outbox-size`: a view says hello and then reads nothing while the program sends it 60 times 300000 characters. The run does not wait for it, the other view follows to the end, and the one that does not read is away.
12. **A view that comes back, and the declared assets** (0.11.0, [ui-wire#29](https://github.com/egao1980/ui-wire/issues/29), [ui-wire#26](https://github.com/egao1980/ui-wire/issues/26)).
   - A peer goes before it read anything, and returns without a commit: it gets the tree. After it acknowledged commit 2, the same hello gets the ops since then.
   - Failure path: a server path as an asset signals `wire-asset-error`; `continue` leaves it out, and `wire-endpoint-assets` returns the rest.
13. **A resize that was lost, and whose note wins** (0.12.0, [ui-wire#30](https://github.com/egao1980/ui-wire/issues/30), [ui-wire#34](https://github.com/egao1980/ui-wire/issues/34)).
   - A laptop reports a new width as the link breaks, and the run never reads it. On its return the view says its facts and notes again, and the run has the width.
   - While the laptop is away its state is taken over from the phone, and the laptop notes something else. The run keeps its copy and says so with a second `restoration`; both ends then agree.
   - Failure path: a view that reports more facts than `:max-facts` allows is answered `error malformed` with the limit.
14. **Where nodes go in a view that solves nothing** (0.13.0, wire 1.3, [ui-wire#33](https://github.com/egao1980/ui-wire/issues/33)). The workbench of ui-layout's gallery, solved at the run for each view.
   - Two views of different sizes report them as facts, and each is told its own rectangles with `layout`. No commit is made for it.
   - 100 widths of a drag that the view does not read in time are two messages, the first and the last.
   - A width is lost with the link. After the return the facts come first, then the places for the new width.
   - A view of wire 1.2 is told nothing.
15. **A view that notes without end** (0.14.0, [ui-wire#36](https://github.com/egao1980/ui-wire/issues/36)). The endpoint is made with `:max-notes` 3.
   - A greedy view notes state for 200 nodes that do not exist. The run holds three of its notes, and all of another view's.
   - Its notes for nodes that are there take the places of those.
   - Failure path: one more for a node that is there is answered `error malformed` with the limit. The view goes on, and its next click is applied.
16. **Peers that come and go, and the host of an asset** (0.15.0, [ui-wire#39](https://github.com/egao1980/ui-wire/issues/39), [ui-wire#41](https://github.com/egao1980/ui-wire/issues/41)). The endpoint is made with `:max-gone-views` 3.
   - Ada comes once and Bo 20 times, a new view each time. The run holds what Bo's last two views left, and Ada's.
   - Ada opens another page, and the program hands her the record.
   - Failure paths: a limit of 0 is a `type-error`; an asset whose host has a `;` signals `wire-asset-error`, and `continue` leaves it out.
