# Policy demo: layered agent permissions on Datalog

`harness-demos-policy` uses **policy-protocol 0.9.0** (Track L) from GHCR to decide a coding agent's tool calls. It loads three settings layers from text, decides twelve tool calls, explains them, and shows the conditions and restarts. Sections 7 to 11 show what 0.2.0 and 0.3.0 added: one policy shared by 8 threads, `(:exact …)` patterns, named defaults, numeric thresholds, proof text and canonical loading. Section 13 shows 0.4.0: named defaults scoped to one action (`:for-action`). All of it runs on **logic-protocol 0.4.1** with the **logic-backend-datalog 0.4.1** backend, and section 12 shows what logic-protocol 0.3.0 and 0.4.0 added. Everything is in [`src/demo.lisp`](src/demo.lisp), and [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/policy
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-policy")' \
  --eval '(harness-demos-policy:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. There is no model, network or git step, and it runs in about two seconds once the packages are installed. Section 7 starts 8 real threads (bordeaux-threads) twice for the policies and once for a logic program.

## What each section shows

1. **A layered policy, loaded from text.** Each layer is a `(defpolicy …)` string read by `load-policy`. The text is read as data: `*read-eval*` is off and symbols go into a temporary package. The layers, outer first:
   - **user** uses `:last-match` with `:default :ask`. A broad `ask` on `Bash` comes first, then `permit Bash(git *)`, `ask Bash(git push *)`, `permit Bash(make *)`, `Read`, `Edit`, and `WebFetch` on the host `github.com` (subdomains included).
   - **project** uses `:forbid-overrides`. It has `permit Read(src)` as a `(:path "src")` pattern, `forbid Read(.env*)`, `forbid Bash(rm -rf *)`, and `forbid Edit` when `(and (mode :plan) (not (approved :plan)))`. A malformed rule (`:resource 42`) is skipped.
   - **session** uses `:last-match`. It has `ask Bash(make *)`, then `permit Bash(make *)` when `(sandbox :confined)`, with the obligation `(:run :confined)`.

   The two combining modes give different answers on the same rules: `Bash(git status)` is a permit by `user-git` under `:last-match` and an ask by `user-bash` under `:forbid-overrides`.
2. **Decisions.** The table has twelve requests. Each row shows the effect, the deciding layer, the deciding rule (or the layer default), and the feedback or obligations. An inner layer can only tighten the result: the project forbids `.env`, `rm -rf` and edits in plan mode, the session asks for an unconfined `make test`, and `WebFetch(evil.example)` falls to the user default (ask).
3. **Proof and why-not.** `policy-explain` prints the permit of `make test` in a sandbox, followed by the trace of each layer. It also prints `policy-proof-text` (new in 0.2.0: rule ids, the request's action and resource, no internal relations; since 0.4.1 the action check comes first, next to the resource check, not nested under it), then the root of the raw logic-protocol proof cut with `truncate-proof` for contrast. Then `decision-why-not` is called on four rules:
   - `:resource` on the forbidden `Read(.env)`;
   - `:condition`, with the false literal, for plan-mode editing: `("mode" "plan")`, canonical strings since 0.2.0 (was `(#:MODE :PLAN)`);
   - `:overridden`, an earlier match that a later one replaced;
   - `NIL` for a rule that decided its own layer before an inner layer tightened the result.
4. **Conditions and restarts.** This section shows the `handler-bind` that loaded the layers. It invoked `skip-rule` on the `policy-syntax-error`, so the other four project rules were kept. It also lists the restarts that the handler sees (`skip-rule` and `use-value` from policy-protocol).
5. **A budget.** `evaluate-policy … :budget 4` signals `logic-budget-exceeded`. The handler invokes `continue`, and each `continue` grants another 4 steps. The evaluation finishes with the same decision and obligations as the run without a budget.
6. **Under the hood.** Each layer compiles once to a stratified Datalog program on logic-backend-datalog. The section prints the size of each program. Requests are evaluated with `:assume`, so the programs never change.
7. **Threads.** One shared policy, read from 8 real threads (bordeaux-threads), 200 requests each. Every answer (effect, rule, obligations, feedback, default-p) is compared with the one computed on one thread first. The shared policy is fresh, so its first compile races too; afterwards every thread holds the same compiled program.
   - plain policy (`:forbid-overrides`, no default): permit, forbid, ask and no-decision mixed, including a sandbox obligation and a threshold; 1600 evaluations, **0 wrong, 0 errors**, about 45 ms;
   - the layered user / project / session policy of section 1: **0 wrong, 0 errors**, about 80 ms.

   Then logic-protocol on its own: one program (transitive `reach`, and `cut-off(x) :- node(x), not reach(start, x)`), 8 threads x 200 calls of `query` and `holds-p` with `:assume ((edge n5 xJ))`. Each call should see 9 cut-off nodes. Afterwards the program's base facts and model are unchanged and no assumed `edge` fact leaked. **0 wrong, 0 errors** in 1600 calls, on each of six runs. With 0.4.0, 5 to 10 calls per run came back wrong (`reach start xJ` held, yet `cut-off` was the unassumed model): the compiled plans shared scratch slots that each call wrote in place. Fixed in logic-backend-datalog 0.4.1 ([#11](https://github.com/egao1980/logic-backend-datalog/issues/11)). The demo still prints up to six examples if any call goes wrong.
8. **`(:exact "X-*")` against the glob `"X-*"`.** Nine resources containing `*`, `?`, `/` and `\`. The exact pattern permits only `X-*` itself; the glob permits every `X-…` (including `X-\*`, as backslashes count as slashes); both are case-sensitive (`x-*` is no-decision).
9. **A named default.** `:default (forbid :id "origin-not-allowed" :feedback "…")` on an origin allow list. `policy-default-rule` is the default (not one of `policy-rules`). For `Origin(evil.example)`: `decision-rule` is `origin-not-allowed`, `decision-default-p` T, `decision-feedback` the text, `policy-explain` names it, `decision-why-not` is NIL for it and `:resource` for the permit rule. For an allowed origin the default's why-not is `:overridden`. Its `policy-proof-text` is printed too.
10. **Numeric thresholds.** `(>= (in-progress client) 3)` asks and `(> (in-progress client) 5)` forbids, under `:last-match`. Context values 2, 3, 4, 5, 6, 40 give permit, ask, ask, ask, forbid, forbid. Another key (`server`) is no match (permit by `spawn`). A string `"4"` and a name `four` are not numbers: the first threshold that meets one forbids, with feedback that names the fact and not its value (0.9.0; skipped until 0.8.1). A float `3.5` and a ratio `7/2` compare as numbers. Stored conditions are canonical (`(:>= ("in-progress" "client") 3)`). The proof text prints the condition once (since 0.4.1), then the context fact and `check (>= 4 3)`; why-not `flood` gives the false comparison.
11. **Loading sexp text.** A rule read by `load-policy` holds no uninterned symbols; its condition is canonical and the why-not literal reads `("mode" "plan")`. Text with circular structure (`#1= … #1#`) signals `policy-syntax-error` ("refused syntax (label)"); the handler lists the restarts and invokes `use-value` with a deny-all policy, which `load-policy` returns.
12. **logic-protocol 0.4.0.** `+reserved-relation-names+`, and the error text when a rule or a query uses `next`, `choice`, `glob` or `weak` as a relation (each names the word and what it is for). `add-rules` on a chain of rules `r(i) :- r(i-1)`: 250 rules in under 1 ms, 1000 in about 5 ms (one stratification per batch); the same 1000 rules one `add-rule` call at a time take about 830 ms. `explain` of `(r1000 a)`: the full proof has height 1000 and 1000 `proof-rules`; with `:depth 3` it has height 4, its four rules root first, and the depth-3 node is `proof-truncated-p`; the full proof is unchanged.

13. **Scoped named defaults (0.4.0).** One CORS-style policy with three `(default (forbid :id … :for-action "Origin" | "Method" | "Header" :feedback …))` clauses and one permit per action. `policy-defaults` lists them in the order they are tried; `policy-default` and `policy-default-rule` are NIL (no default for every action). The table shows each default fires only for its own action: `Origin(evil.example)`, `Method(DELETE)` and `Header(x-other)` are each forbidden by their own default (`decision-default-p` T); `decision-why-not` is NIL for the default that decided, `:action` for the other two, and `:overridden` when a permit decided. `Cookie(session)` matches no default and is no-decision. `policy-explain` names the action ("default method-not-allowed (forbid) for action \"Method\""), and `policy-proof-text` shows the matching default and the one it skipped. A plain `(default (ask …))` with no `:for-action` catches every other action (`Cookie` → ask by `anything-else`), after the scoped ones. Two errors, each a `policy-syntax-error` handled with `use-value`:
   - two defaults for every action ("more than one default for every action"): `use-value :ask` gives the policy a plain ask default;
   - the same glob twice ("two defaults for action \"Method\""): `use-value` with one scoped default keeps `m1` only.

   Here `use-value` replaces the defaults and keeps the policy (name `two` / `dup`); in section 11 it replaces the whole policy.

## Rough edges found

All fixed:

- proofs in internal relations with no printer ([policy-protocol#3](https://github.com/egao1980/policy-protocol/issues/3)), uninterned why-not literals from text ([#4](https://github.com/egao1980/policy-protocol/issues/4)), in 0.2.0;
- concurrent `:assume` reads on one logic program missed a change derived through `not` in a few calls out of 1600 (section 7): [logic-backend-datalog#11](https://github.com/egao1980/logic-backend-datalog/issues/11), fixed in 0.4.1;
- `policy-proof-text` printed a lone threshold condition three times and nested the action check under the resource check (sections 3 and 10): [policy-protocol#12](https://github.com/egao1980/policy-protocol/issues/12), fixed in 0.4.1.
