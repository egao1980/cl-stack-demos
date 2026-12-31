# Clients and servers from an OpenAPI document

`harness-demos-openapi-import` shows `parse-api`, `define-client` and `define-server` of **openapi-protocol 0.5.0** ([#15](https://github.com/egao1980/openapi-protocol/issues/15), [README](https://github.com/egao1980/openapi-protocol#clients-and-servers-from-a-document-050)).

[`library.yaml`](library.yaml) describes a small API. [`src/library.lisp`](src/library.lisp) makes both sides from it; the only code written by hand is three handlers. They talk over 127.0.0.1:18641. [`demo-output.txt`](demo-output.txt) is the last run; the cl-repo sync and compile output before it is cut.

```bash
cd harness/openapi-import
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-openapi-import")' \
  --eval '(harness-demos-openapi-import:run-demos)' > demo-output.txt 2>&1
```

1. **Reading.** The operations of the document; through JSON and back with nothing lost, the `x-table` key too; a reference to a missing file as `unresolved-reference`, then with the restart `use-value`.
2. **Calls.** `(add-book '(:title "SICP" …))` returns a `library-schemas:book`. What the list handler got: checked query values and the bearer token.
3. **Errors.** A 404 as `api-client-error` with its decoded body; the restarts `use-value` and `retry-request`; a bad body stopped before it is sent; a bad query answered 422 by the server; an operation without a handler, 501.
4. **Another target.** A backend with one method, `generate-call`, that prints curl commands.
5. **A large document.** The Matrix client-server API: read, written as a source file, compiled and loaded; the two operations the server leaves out, because their paths differ from another one only by a space.

After a change to `library.yaml`, recompile `src/library.lisp`: the document is read when the macros expand.
