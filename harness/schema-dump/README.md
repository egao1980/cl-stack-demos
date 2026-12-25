# schema-dump: type-directed `dump` and `dump-field`

`harness-demos-schema-dump` shows **schema-protocol 0.9.0** from GHCR:

- [schema-protocol#34](https://github.com/egao1980/schema-protocol/issues/34) (0.4.0): a `list` / `(list X)` slot dumps as a vector, so JSON gets an array, and NIL gives `[]` (0.3.x gave a Lisp list, and `false` for NIL). The new generic function `dump-field (schema-name slot-name value)` is called once per written slot; `eql` methods shape the wire, `call-next-method` gives the default.
- [schema-protocol#39](https://github.com/egao1980/schema-protocol/issues/39) (0.4.1): `parse` takes those vectors back into list slots without `:coerce`, so `(parse 'x (dump obj))` works again.
- [schema-protocol#35](https://github.com/egao1980/schema-protocol/issues/35) (0.5.0): class option `(:nil-is-absent t)`. NIL in an `:optional` slot counts as absent: `dump` leaves the key out, `validate` skips it, `parse` of `false` stores NIL. Inherited; `(:nil-is-absent nil)` turns it off. New export `schema-nil-is-absent-p`.
- [schema-protocol#43](https://github.com/egao1980/schema-protocol/issues/43) (0.8.0): `parse` signals `schema-field-invalid` for each bad field inside its `use-value` / `skip-field` / `use-default` restarts. A handler that declines gets the old behaviour: every issue in one `schema-validation-error`.
- [schema-protocol#41](https://github.com/egao1980/schema-protocol/issues/41) (0.9.0): `validate-field` runs once per sequence field with the whole parsed list or vector, `()` included, never with one element. No call when the field already has an issue. Breaking for methods that expected elements.

Every result with a known answer is checked (36 checks). The code is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11 (compile output cut).

## Run

```bash
cd harness/schema-dump
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-schema-dump")' \
  --eval '(uiop:quit (if (harness-demos-schema-dump:run-demos) 0 1))'
```

No network after the packages are installed. Exit 1 when a check fails.

## What each section shows

1. **List slots as arrays.** A `ticket` with `(list string)`, `list`, `(list mark)`, `(vector integer)` and `t` slots. Lists become vectors, NIL becomes `#()`, nested schema objects become tables, the alist in the `t` slot stays an alist. The JSON (jzon backend) has `"watchers":[]`. `:as :plist` carries the same values.
2. **`dump-field` methods.** On `account`: the `role` keyword dumps as `"team_admin"`; a second method calls the default and trims strings.
3. **Round trip.** `parse` of the dumped table gives lists back, nested `mark` included; a JSON array decoded by jzon goes into a `(list string)` slot.
4. **Failure path.** A string for a `(list string)` slot: `schema-validation-error` with its issue path and message. A `validate-field` check on `id` calls `schema-fail`; `handler-bind` takes the `use-value` restart with `"T-42"`.
5. **`(:nil-is-absent t)`.** A `contact` with NIL in optional string, boolean and list slots dumps as `{"manager":null,"name":"Ada"}`: the NILs are left out (the list too, not `[]`), `:null` is still written, `validp` is true. Setting a slot to NIL again drops the key, no `slot-makunbound` needed. A child inherits the option; `legacy-contact` turns it off and NIL fails `validp` there. `parse` of `"nickname":false` stores NIL. Failure path: a required `name` of `false` still fails with `expected STRING`; an empty name fails a `validate-field` check and `handler-bind` takes `use-value` with `"anonymous"`.
6. **Field restarts.** A `signup` with name `false`, age `"old"` and plan `7`. The `schema-field-invalid` handler takes `use-value "guest"` for name, `skip-field` for age, `use-default` for plan: the result dumps as `{"name":"guest","plan":"free"}`. Failure path: a handler that only counts the signals (3) declines, and `schema-validation-error` lists all three issues.
7. **`validate-field` on a whole list.** A `team` with `(members (list string))`: the hook gets `("ada" "alan")` in one call (a vector in the source too), and a nested `mark` keeps its own field hook. A string for `members` fails the type check and the hook is not called. A duplicate check on the list fails `["ada","ada"]`. Failure path: `[]` reaches the hook, `schema-fail` reports at `("members")` and `handler-bind` takes `use-value` with `("owner")`.

## Issues found

- [schema-protocol#39](https://github.com/egao1980/schema-protocol/issues/39): 0.4.0 `parse` refused its own dump output for list slots. Fixed in 0.4.1.
- [schema-protocol#41](https://github.com/egao1980/schema-protocol/issues/41): `validate-field` sees each element of a sequence slot, never the whole list. Fixed in 0.9.0, shown in section 7.
- [schema-protocol#43](https://github.com/egao1980/schema-protocol/issues/43): a type mismatch in `parse` is collected after the field loop, so `use-value` / `skip-field` were not active for it. Fixed in 0.8.0, shown in section 6.
