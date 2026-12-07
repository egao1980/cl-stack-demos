# JSON Schema demo

`harness-demos-json-schema` shows **schema-protocol-json 0.5.0**, full JSON Schema for drafts 2020-12, 2019-09, draft-07, draft-06 and draft-04 ([README](https://github.com/egao1980/schema-protocol-json#readme); PRs [#14](https://github.com/egao1980/schema-protocol-json/pull/14) validator, [#15](https://github.com/egao1980/schema-protocol-json/pull/15) `/formats` and `/http`, [#16](https://github.com/egao1980/schema-protocol-json/pull/16) CLOS compile, [#17](https://github.com/egao1980/schema-protocol-json/pull/17) Node cross-check; [#10](https://github.com/egao1980/schema-protocol-json/issues/10)).

Everything runs against the GHCR packages through cl-repo. [`cases.json`](cases.json) holds the schemas' documents, the spec's expected answers, and a reason for every result where a validator differs. The Lisp demo, [`node/check.mjs`](node/check.mjs) (ajv, @hyperjump/json-schema) and [`python/check.py`](python/check.py) (python-jsonschema) all read it. [`demo-output.txt`](demo-output.txt) is the last run, from the version line on; the cl-repo sync and compile output before it is cut.

## Run

The Node validators (once, or when `node/package-lock.json` changes; Node 26, nothing global):

```bash
cd harness/json-schema/node
npm ci
```

The demo (it starts `node` and `uv run --with 'jsonschema[format]' python` itself):

```bash
cd harness/json-schema
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-json-schema")' \
  --eval '(harness-demos-json-schema:run-demos)' > demo-output.txt 2>&1
```

No network beyond 127.0.0.1 (npm and uv fetch their packages once). The schema server listens on 127.0.0.1:18741.

## What each demo shows

1. **An order API in 2020-12.** [`schemas/order-api.json`](schemas/order-api.json): `$defs`, `$ref` to embedded `$id`s and JSON pointers, a category tree through `$dynamicRef` / `$dynamicAnchor`, `unevaluatedProperties` (root, user, shipping, category), `if`/`then`/`else`, `dependentSchemas`, `prefixItems` with `contains` / `minContains` / `maxContains`, `multipleOf`. One `compile-validator`, 14 documents, each checked against the expected result. `price-19.99` is valid (`multipleOf 0.01`; ajv and Python say invalid, section 9). The same validator in 4 threads gives the same counts.
2. **Error output.** `evaluate-instance` with `:flag`, `:basic` (21 units for one bad order, each with `instanceLocation` and `keywordLocation`; one in full with `absoluteKeywordLocation` through `$ref "user"`) and `:detailed`. The detailed path for a grandchild category runs through `$dynamicRef` twice and ends in the category schema. `validate-instance` signals `json-schema-validation-error`, a `schema-protocol:schema-validation-error`, with 10 leaf issues (path, message).
3. **Dialects.** Six small schemas, each with `:draft` `:draft-04`, `:draft-07`, `:2019-09`, `:2020-12`: `$ref` siblings, `const`, `contains` + `minContains 0`, `prefixItems`, `unevaluatedProperties`, `dependencies`. `$schema` wins over `:draft`. A 2020-12 schema `$ref`s a registered draft-07 document, and each keeps its own `$ref` rules. Boolean `exclusiveMaximum` in draft-04 against numeric later.
4. **`format`.** `/formats` installs 17 checkers. date-time, email, ipv4, ipv6, uri, idn-hostname values with `:format-assertion` off (all valid: an annotation) and on. Then a custom `register-format-checker "sku"`, and a custom meta-schema with the format-assertion vocabulary that makes `format` assert by itself. Six values get the wrong answer. Each is a known gap in the owning library (`known gap:` lines): [datetime-protocol#19](https://github.com/egao1980/datetime-protocol/issues/19) (Feb 30 accepted, leap second refused), [mail-protocol#25](https://github.com/egao1980/mail-protocol/issues/25) (no `@` accepted), [ip-protocol#5](https://github.com/egao1980/ip-protocol/issues/5) (IPv4 tail refused), [cl-stack#672](https://github.com/egao1980/cl-stack/issues/672) (a space in a URI), [cl-stack-idna#6](https://github.com/egao1980/cl-stack-idna/issues/6) (a 64-octet label).
5. **Remote `$ref`.** [`schemas/remote-order.json`](schemas/remote-order.json) refers to `http://127.0.0.1:18741/schemas/address.json`, which refers to `country.json`. A loopback http-server-protocol server on Hunchentoot serves [`schemas/remote/`](schemas/remote/) and logs every request.
   - The default resolver is offline: `json-schema-ref-error`, restarts `use-value` and `register-schema`, no request.
   - `handler-bind` invokes `register-schema` with a local copy (twice: address, then country). `use-value` with `true` lets any address pass.
   - `make-http-resolver :allowed-hosts ("127.0.0.1")` on http-backend-async fetches both documents. The same resolver compiles again from its cache (no request); a new one fetches again.
   - A host that is not allowed is refused before any request. A 404 is a `json-schema-ref-error` ("HTTP status 404"). A 200 KB schema is refused under `:max-bytes 65536` (`json-schema-limit-error`) and taken under the default 4 MB.
6. **Schema-classes.** `compile-schema` turns a 2020-12 customer schema into a `schema-class` with a nested address class. `schema-protocol:parse` takes good documents and fills `age` from `default`. It rejects a bad pattern, a bad nested field, an extra key, a `oneOf` with no match and repeated tags. `emit` writes 2020-12 back (valid against the meta-schema) and draft-07 (`definitions`). **Known gap, [schema-protocol-json#19](https://github.com/egao1980/schema-protocol-json/issues/19)** (filed by this demo): the emitted schema drops `oneOf` (it becomes `anyOf` of two plain strings) and `uniqueItems`. Two documents the class rejects are valid against the emitted schema.
7. **Conditions.** A bad pattern (`json-schema-regex-error`), `"$ref": 5` (`json-schema-invalid-schema`), a `$ref` loop (`json-schema-ref-cycle`), `:max-depth 64` against nested arrays (31 levels pass, 32 signal `json-schema-limit-error`: two evaluations per level). An unknown `$schema` with `use-value :draft-07`. A meta-schema that requires an unknown vocabulary, with `continue`.
8. **JSON-Schema-Test-Suite.** The copy inside the package (`tests/suite`, commit `e2a68a15`), run by the demo's own small runner, per draft: required, `optional/`, format-assertion. Required passes in full for every draft, and the counts match the package README. Each draft takes milliseconds.
9. **Cross-check.** 93 runs from `cases.json` (instance × draft × format off/on) through ajv 8.20.0 + ajv-formats, @hyperjump/json-schema 1.18.1 and python-jsonschema 4.26.0. Each column is counted against the spec's answer: ours 87, hyperjump 91, python 88, ajv 83 of 93. All six of our misses are the format gaps in section 4. Every run where anyone differs is listed, with the reason from `cases.json`, for example:
   - ajv: an untriggered `dependentSchemas` with `properties` hides the root's properties from `unevaluatedProperties`. A valid order fails.
   - ajv: `$ref` siblings are applied in draft-04/07; ajv-draft-04 applies `const` and `contains`.
   - ajv and Python: `multipleOf 0.01` on 19.99 in binary floating point.
   - hyperjump and Python: no `dependencies` in 2019-09+ (the suite tests it only in `optional/`).
   - Python: email only looks for an `@`; second 60 is refused. ajv: no idn-hostname; email without quoted local parts.
10. **Benchmark.** Compile once, then 100 000 validations (Python: 10 000) alternating a valid and an invalid order. On one Apple M-series run: ajv 0.2 µs, ours 2.7 µs, hyperjump 8.6 µs, python-jsonschema 220 µs per validation. A rough guide, not a gate.

## Notes

- The suite table uses the package's vendored copy through `asdf:system-relative-pathname`. The demo has its own runner, so it does not load the package's Rove tests.
- The ajv `dependentSchemas` bug is upstream ajv. It is noted here and not filed.
