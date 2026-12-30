# Micro on Miser with two simultaneous views

[Watch the film](live.mp4) · [Read the recorded output](demo-output.txt)

The terminal reports that `1H` takes one minute. In the browser, ask GPT-5.4 mini to fix the parser. Back in the terminal, extend the function to mixed durations. The browser checks `1H`, `1h`, `15m`, `2H05m` and `1h30m`. Both views now show `(60 60 15 125 90)`.

The script types each character and waits for the other frontend to echo the draft. Micro streams OpenAI Responses and evaluates complete replies. Open **Thinking summary** in each view to see the provider's summary as multiline Lisp comments. The `;;@think` tag stays in Micro's history. The next Responses request includes that block even when the panel is closed.

The exercise uses an in-memory version of the [Zed sample](../../zed-sample/) bug. Like [Home energy](../../ui-energy/), both frontends stay connected. A single `ui-protocol` run hosts the WebView backend. A `ui-wire` channel attaches a terminal view to it. The terminal is a 90×40 headless terminal emulator. The web pane is a Chromium screenshot. The film pairs captures between UI commits, shortens the waits and holds results for reading.

## Record a new session

Use macOS with `cl-repo`, Roswell, a stack-ready `miser` on PATH (`ros -L miser/system`), Chrome or Chromium, Swift and ffmpeg. The recording used Miser 2cf6dc2 on Apple silicon. The driver checks the host with `lisp-implementation-type` and runs the same check through Micro in a fresh Miser image.

This makes paid OpenAI requests and evaluates the replies as Lisp. Use a disposable environment without private files or unrelated credentials. The driver removes `OPENAI_API_KEY` from the environment before starting the evaluation process. The temporary working directory provides no sandbox.

With `OPENAI_API_KEY` exported, run from this directory

```sh
sh record.sh
```

This replaces `live.mp4` and `demo-output.txt` after a successful run. Replies and timings vary. The recorder requires at least one provider summary so the film can show both disclosures. It checks `3H` and `9m` after the last frame as well. Keep the temporary capture directory private. To re-encode without another model request, run `sh encode.sh /absolute/path/to/captures`. For an offline demo, use [the scripted UI](../README.md#shared-ui-on-three-backends).
