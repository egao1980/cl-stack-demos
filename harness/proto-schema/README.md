# Proto schema demo: `.proto` files as schema classes

`harness-demos-proto-schema` is a tour of **schema-protocol-proto 0.3.0** on **schema-protocol 0.3.1** from GHCR: a proto3 file read with no `protoc`, turned into schema classes, filled from a hash table and written back.

The file is [`protos/shop.proto`](protos/shop.proto): a nested message, an enum, a `oneof`, a `map`, a packed `repeated sint32`, a `google.protobuf.Timestamp` field, reserved ranges and a service with a streaming method. 16 results are checked. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/proto-schema
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-proto-schema")' \
  --eval '(harness-demos-proto-schema:run-demos)' > demo-output.txt 2>&1
```

No network step after the packages are installed. `run-demos` returns `NIL` when a check fails.

## What each section shows

1. **`parse-schema :format :proto :message "Order"`.** The main class and all types the file made (`SHOP.V1.ORDER`, `SHOP.V1.ORDER.LINE`, the enum `SHOP.V1.STATUS`, ...). Slot names follow Lisp style (`created_at` → `CREATED-AT`). The class annotation has the full name, package, syntax, file options, oneofs and reserved ranges.
2. **`:proto` slot annotations.** Field number, label, scalar, buffer-protocol `:type` (`:i32`, `:u32`, `:i64`), wire `:encoding`, `:packed t` for the proto3 repeated `sint32`, `:enum`, `:message` (the nested `shop.v1.Order.Line`), `:map (:key "string" :value "string")`, `:well-known "google.protobuf.Timestamp"`, `:oneof "payment"`.
3. **`find-proto-file "shop.proto"`.** Package, imports, options, message and enum names, and the service with both methods (`WatchOrders` has `:output-stream t`). `proto-enum-info` for `Status`.
4. **`schema-protocol:parse` from a hash table.** Proto field names as keys, `"STATUS_OPEN"` read as `:status-open`, nested `Line` tables as `Line` instances, the map as a hash table. `dump :as :alist` gives the same data back. The registered `google.protobuf.Timestamp` type (shape only; codecs live on the protobuf side).
5. **`emit-proto`.** The whole file written back (imports, options, enum, nested message, oneof, reserved, service), parsed again: the slot facts match. Then `emit-proto` of one message, which brings the enum it uses.
6. **`proto-schema-error`.** A field with no number: `<string>:3:13: expected an integer, got ";"`, with line and column slots.

## Issues found

- [schema-protocol#20](https://github.com/egao1980/schema-protocol/issues/20): `dump :as :plist` puts each value before its key. The demo prints it and checks `:alist` instead.
- [schema-protocol-proto#6](https://github.com/egao1980/schema-protocol-proto/issues/6): `parse` takes two members of one `oneof` (`card_token` and `voucher_code`); protobuf allows one. Printed in section 4.
