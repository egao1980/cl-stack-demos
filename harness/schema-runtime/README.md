# Schema runtime demo: schemas made from data

`harness-demos-schema-runtime` shows **schema-protocol 0.7.0** `make-schema`, `remove-schema`, `defschema (:accessors nil)` and `schema-type-warning` from GHCR ([schema-protocol#32](https://github.com/egao1980/schema-protocol/issues/32), brief: [schema.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/schema.md)).

The scene: a plugin host reads record declarations from a manifest (plain lists) and makes one schema per record at run time. No accessor is defined, so slots may be named `count`, `type` or `position` in a package that uses `cl`. Records are dropped again with `remove-schema`. command-protocol 0.1.2 builds its argument schemas the same way.

Every result is checked (16 checks); the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). Output of one run: [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/schema-runtime
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-schema-runtime")' \
  --eval '(uiop:quit (if (harness-demos-schema-runtime:run-demos) 0 1))' > demo-output.txt 2>&1
```

No network after the packages are installed. A run takes a few seconds.

## What each section shows

1. **make-schema from data.** Two named schemas from the manifest; `parse` / `dump` / validation as for `defschema`. Slots `cl:count`, `cl:type`, `cl:position` hit no package lock; no accessor is defined.
2. **Anonymous schema.** NAME NIL: not in `list-schemas`; `parse` and `dump` take the class object.
3. **`defschema (:accessors nil)`.** No default accessors; an explicit `:accessor` still counts.
4. **remove-schema.** `T`, then `NIL`; the name leaves `list-schemas` and `find-class`; an instance made before still dumps.
5. **Failure paths.** A slot type that does not exist yet signals `schema-type-warning` (a `style-warning`) at definition; a `handler-bind` invokes `muffle-warning` and keeps the class; after `deftype` it parses. `:accessor` in `make-schema` signals `schema-error` and defines nothing.

## Issues found

None.
