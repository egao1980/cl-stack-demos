# Logic check-model demo: an independent checker for Datalog models, proofs and why-nots

`harness-demos-logic-check-model` is a tour of **`check-model`**, the model and proof checker that **logic-protocol 0.5.0** adds to its `logic-protocol/conformance` system ([logic-protocol#13](https://github.com/egao1980/logic-protocol/issues/13), PR [#15](https://github.com/egao1980/logic-protocol/pull/15)). It runs against the **logic-backend-datalog 0.4.2** backend. Both come from GHCR.

The checker shares no code with any backend. It reads a program through the front functions (`program-rules`, `program-facts`, `explain`, ...) and evaluates rule bodies and built-ins itself with a naive nested loop. The demo gives it a small access policy: who can reach which host through a network with a cycle, and who is allowed or denied there. The policy uses recursion, a `>=` built-in and stratified negation. The checker accepts the backend's model, proofs and why-nots, and refuses wrong ones planted by hand.

Every expected value in the self-checks was worked out by hand (comments in [`src/demo.lisp`](src/demo.lisp)). The summary line reports the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run: 67 checks, 0 mismatches.

## Run

```bash
cd harness/logic-check-model
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-logic-check-model")' \
  --eval '(harness-demos-logic-check-model:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. There is no model, network or git step, and a run takes a few seconds. The `.asd` depends on `"logic-protocol/conformance"`, which brings in Rove and bordeaux-threads.

### Cross-check with clingo

[`python/model.py`](python/model.py) is the same program in ASP. It prints the derived relations in the demo's format:

```bash
uv run --no-project --with clingo python -I python/model.py > python/model-output.txt
```

clingo 5.8.3 finds one stable model with 87 atoms. Its `reach`, `can-reach`, `allowed` and `denied` blocks ([`python/model-output.txt`](python/model-output.txt)) are line for line the same as the ones in section 1 of `demo-output.txt`.

## The policy

```lisp
(rule (reach ?x ?y) :- (link ?x ?y))
(rule (reach ?x ?z) :- (link ?x ?y) (reach ?y ?z))
(rule (entry ?u ?h) :- (member ?u ?g) (grants ?g ?h))
(rule (can-reach ?u ?h) :- (entry ?u ?h))
(rule (can-reach ?u ?h) :- (entry ?u ?e) (reach ?e ?h))
(rule (allowed ?u ?h) :- (can-reach ?u ?h) (clearance ?u ?c) (sensitivity ?h ?s)
                         (>= ?c ?s) (not (suspended ?u)))
(rule (denied ?u ?h) :- (can-reach ?u ?h) (not (allowed ?u ?h)))
```

Seven hosts, `gw web app db vpn admin logs`, have a sensitivity from 0 to 3. `app` links back to `web`, so the links have a cycle. Developers and contractors come in at `web`, ops at `vpn`. Alice, bob, carol, dave and erin have clearances 3, 2, 2, 1 and 3. Erin is suspended.

## What each section shows

1. **The model, checked.** The rules, the three strata from `stratify`, and the derived relations (17 `reach`, 18 `can-reach`, 10 `allowed`, 8 `denied`; 87 facts in all, the same counts as worked out by hand). `(check-model policy)` returns T in about 2 ms. It checks that the model is closed and supported stratum by stratum, and it explains a sample of absent facts. `:why-not` with twelve named absent facts, and the empty program, are accepted too.
2. **Proofs and why-nots.** `explain` trees for `(allowed alice db)` (the `>=` and the `not` it read are shown on the node), `(denied bob db)` and `(reach web web)` (through the cycle). `check-proof` accepts each one. Why-nots: `(allowed carol admin)` and `(allowed dave db)` fail at literal 3, `(>= ?c ?s)`. `(allowed erin vpn)` fails at literal 4, `(not (suspended erin))`. `(allowed alice admin)` fails at literal 0. `(can-reach dave admin)` has one reason per matching rule. `check-why-not` accepts all of them.
3. **Planted wrong answers (the headline).** Each check gets input that is wrong in one known way. The checker signals `model-check-failure`, and the demo prints its `model-check-problems`:
   - **Extra fact:** `(allowed carol admin)` added to the model gives `:unsupported` (no proof) and `:negated-atom-holds` (the proof of `(denied carol admin)` read `(not (allowed carol admin))`). An extra base link with none of its consequences gives seven `:not-closed`, one per missing `reach` fact.
   - **Missing fact:** dropping `(reach web db)` gives `:not-closed`, plus `:proof-fact-not-in-model` from the proofs that used it. Dropping `(denied dave db)` gives `:not-closed` in stratum 2. Dropping the base fact `(suspended erin)` gives `:base-fact-missing` plus three `:not-closed` `allowed` facts for erin.
   - **Cyclic proofs:** a finite hand-built tree where `(reach web app)` lies below itself. Every step is a right rule instance, and each subtree alone is accepted. The whole tree gets `:cyclic-proof` "the fact lies below itself". A circular object (a node that is its own descendant) gets "a node lies below itself". Both also report the fact cycle.
   - **Wrong steps:** a proof of `(allowed carol admin)` is refused with `:proof-fact-not-in-model`. Against a model that contains the fact, it gets `:builtin-fails (>= 2 3)`. A base proof of a derived fact and out-of-order bindings are refused too.
   - **Wrong why-not reasons** for `(allowed carol admin)`, whose true reason is literal 3: blaming literal 1 gives `:why-not-literal-holds`, blaming literal 4 gives `:why-not-earlier-literal-fails`, quoting literal 3 wrongly gives `:why-not-wrong-literal`, and no reason at all gives `:why-not-candidates`. So does leaving out the second rule's reason for `(can-reach dave admin)`. A why-not of a model fact gives `:why-not-of-a-model-fact`.
   - **The condition:** its type, `model-check-program` (the program checked) and its report. `model-check-failure` has no restarts. It is a verdict for a test, and the caller handles it (here with `handler-case`).
4. **`checked` around writes.** Each write's delta is compared with new model − old model and old − new, computed by the demo, and with the change worked out by hand:
   - `update :assert ((member dave ops))`: +6.
   - `update :retract ((suspended erin) (link app logs))`: +3 −11. Alice and bob lose `logs`, which they reached only through `app`.
   - `add-rule` of an `audited` rule: +2.

   `checked` runs `check-model` on each new model. Then `update` under a 1-step budget signals `logic-budget-exceeded`. The demo prints the restarts on offer, and a `handler-bind` invokes `use-value :abandoned`. `checked` returns `:abandoned` after checking that the model did not change. `check-delta` on its own accepts a right delta and refuses one with a missing removal (`:delta-removed`) or an extra addition (`:delta-added`).
5. **`check-weak`.** Two weak rules on the policy model: exposure (allowed access to a host of sensitivity 2 or more costs the sensitivity) and denied attempts at level-3 hosts (1 at level 1). `weak-instances` gives 10 instances with their groundings, and `weak-cost` gives `((1 . 4) (0 . 13))`. `check-weak` recomputes both. It accepts them, and refuses a dropped instance (`:weak-instances`, `:weak-cost`), a wrong weight, and swapped groundings (`:weak-groundings`).
6. **Cost.** The same rules on rings of 20 to 160 hosts. `check-model` takes 4 ms on 533 facts and about 0.5 s on 31,137 facts.

## Issues found

None. The backend's model matches the counts worked out by hand and clingo's stable model, and every proof and why-not it gave was accepted. Every planted error was refused with the expected problem kind. Two small notes, which are not bugs:

- A cyclic proof is reported twice: once at the node (`:fact … :why …`) and once as the fact cycle (`:facts …`).
- A why-not reason quotes its literal with only the head bindings applied, e.g. `(>= ?c ?s)` for `(allowed carol admin)`, but `(not (suspended erin))` when the head binds the variable.
