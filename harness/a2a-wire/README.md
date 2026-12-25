# A2A wire demo: three part classes, false data, legacy names, one kind per part

`harness-demos-a2a-wire` shows the wire types of **a2a-protocol 0.8.0** ([a2a-protocol#24](https://github.com/egao1980/a2a-protocol/issues/24)) on the published package. No network: messages go to JSON text and back.

```lisp
(a2a-protocol:make-a2a-message
 :parts (list (a2a-protocol:make-text-part "Summarise the attached report.")
              (a2a-protocol:make-file-part :url "https://example.org/report.pdf")
              (a2a-protocol:make-data-part nil)))   ; JSON false, kept as a data part
;; parts: a2a-text-part, a2a-file-part, a2a-data-part (all a2a-part)
```

[`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/a2a-wire
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-a2a-wire")' \
  --eval '(uiop:quit (if (harness-demos-a2a-wire:run-demos) 0 1))' > demo-output.txt 2>&1
```

`run-demos` returns true when every check passes.

## What each section shows

1. **Three part classes, one wire.** The 0.7.0 constructors give `a2a-text-part`, `a2a-file-part`, `a2a-data-part`; the JSON is the same as before and a round trip keeps the classes. Readers such as `a2a-part-text` answer NIL on another part kind, so `message-text` works on mixed parts.
2. **Falsy data.** A data part holding `false`, `null`, `0` or `""` stays a data part and is written back as it came (`false` = NIL, `null` = `:null`). In 0.7.0 `false` and `null` read as "no data".
3. **Pre-1.0 names.** `message_id`, `context_id`, `task_id`, role `"user"`, `"kind":"text"` and `mimeType` still decode; the message is written back in A2A 1.0 names.
4. **`encode-part` is generic.** A caller's own part kind (a `defschema` subclass of `a2a-text-part`, since the parts are schema classes) adds a method that puts its signer into metadata.
5. **The failure path.** A part with two kinds (`text` and `data`) or none signals `a2a-error` with code -32602. Under `with-a2a-restarts`, a `handler-bind` invokes `use-value` with a replacement part and decoding goes on. `SendMessage` through `dispatch-a2a-method` rejects the same message with -32602.
