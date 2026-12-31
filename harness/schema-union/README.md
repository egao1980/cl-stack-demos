# schema-union: checks that belong to a tagged union

`harness-demos-schema-union` shows, from GHCR:

- [schema-protocol-json#58](https://github.com/egao1980/schema-protocol-json/issues/58) (0.8.7): the keywords beside a union's `oneOf` + `discriminator` are checked when a value is parsed as the union.
- [schema-protocol#58](https://github.com/egao1980/schema-protocol/issues/58) (0.10.0): the hook under it, `(validate-object-as schema object)`, gets the class the caller named. `validate-object` sees only the parsed object, an instance of the variant.

A variant parsed on its own is not subject to the union's checks. Every result with a known answer is checked (14 checks). The code is in [`src/demo.lisp`](src/demo.lisp), the last run in [`demo-output.txt`](demo-output.txt) (Windows, SBCL 2.6.11, compile output cut).

## Run

```bash
cd harness/schema-union
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-schema-union")' \
  --eval '(uiop:quit (if (harness-demos-schema-union:run-demos) 0 1))'
```

No network after the packages are installed. Exit 1 when a check fails.

## What each section shows

1. **JSON Schema.** A `payment` is a `card` or a `transfer`, with `"dependentRequired": {"refund": ["reason"]}` beside the `oneOf`. A refund without a reason is refused as a payment, in a property and in an array item, and accepted as a `card`. The accepted card is valid for `card` and not for `payment`.
2. **A method in Lisp.** `validate-object-as` on `(eql (find-class 'pet))`: a nameless cat is refused as a pet and accepted as a cat. In a slot the issue has the path `("pet" "name")`.
3. **Failure path.** The refused refund in an order signals `json-schema-validation-error`; `handler-bind` takes the property's `use-value` restart with another payment, and the order is made.

## Issues found

- [schema-protocol-json#65](https://github.com/egao1980/schema-protocol-json/issues/65): `compile-schema` of JSON text gives an empty class without an error. The demo decodes the text first.
- [schema-protocol-json#66](https://github.com/egao1980/schema-protocol-json/issues/66): a property named `log` fails when `:package` uses `cl`. The demo's classes are in a package that uses nothing.
