# A2A callers demo: each caller sees only its own tasks

`harness-demos-a2a-callers` shows who is calling an A2A agent served over HTTP, on the published packages:

- **rpc-protocol 0.3.0** ([rpc-protocol#10](https://github.com/egao1980/rpc-protocol/issues/10)): `rpc-protocol:*rpc-principal*`, bound by the serving transport around each handler call; `rpc-serve` passes its options on to the backend.
- **rpc-backend-http 0.3.0** ([rpc-backend-http#15](https://github.com/egao1980/rpc-backend-http/issues/15)): `:authenticate`, a function of the Clack env → principal or `NIL`, called once per request.
- **a2a-protocol 0.5.0** ([a2a-protocol#15](https://github.com/egao1980/a2a-protocol/issues/15)): `serve-a2a` runs each call as `*rpc-principal*`, so a task is seen only by the caller that created it.
- **a2a-backend-jsonrpc 0.3.0** ([a2a-backend-jsonrpc#14](https://github.com/egao1980/a2a-backend-jsonrpc/issues/14)): `make-a2a-app :authenticate`, client `make-jsonrpc-a2a-transport :headers`.

The demo's authenticator looks a bearer token up in a small table and returns a name (`alice`, `bob`) or `NIL`. The agent never sees the token. Every task waits for input, so it stays listed.

```lisp
(a2a-protocol:serve-a2a agent
  :transport (rpc-backend-http:make-http-rpc-transport)
  :host "127.0.0.1" :port 18531 :path "/a2a"
  :authenticate #'authenticate)          ; env → "alice" / "bob" / NIL
```

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on.

## Run

```bash
cd harness/a2a-callers
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-a2a-callers")' \
  --eval '(harness-demos-a2a-callers:run-demos)' > demo-output.txt 2>&1
```

Network: 127.0.0.1 only (ports 18531, 18532). `run-demos` returns true when every check passes.

## What each section shows

1. **`serve-a2a` over rpc-backend-http.** Alice, bob and a caller with no credentials each send a message. `ListTasks` as alice, bob, no credentials and a wrong token: each sees only its own task (the wrong token is the anonymous caller). Bob's `GetTask` of alice's task is an `rpc-error` with code -32001 (task not found); a `handler-bind` in the caller invokes the `use-value` restart to return `:not-visible`. Bob's `CancelTask` of alice's task is refused the same way; alice reads and cancels her own. The extended card is served to alice and refused without credentials.
2. **a2a-backend-jsonrpc.** The same agent behind `make-a2a-app :authenticate`, driven by the client generic functions (`send-message`, `list-tasks`, `get-task`) with the token in `:headers`. Bob's `get-task` of alice's task signals `a2a-task-not-found`.
3. **Two callers at once.** Alice and bob in two client threads, 10 sends and a list each, against the server of section 1: each lists exactly the tasks it created, none shared.
