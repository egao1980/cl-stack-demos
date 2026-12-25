# policy-to-lisp demo: a policy as one plain defun

`harness-demos-policy-to-lisp` uses **policy-protocol 0.8.1** from GHCR (0.7.0 added `policy-to-lisp`, 0.8.0 `policy-relations` and the context check). A trust-settings policy (system anchor, admin and user trust, a weak-key forbid, a named default) is written once with `defpolicy`, compiled by `policy-to-lisp` to one `defun`, committed as [`generated/trust-decision.lisp`](generated/trust-decision.lisp) and run in a bare SBCL with no policy-protocol and no logic backend. This is the shape cl-stack-ssl#81 needs for its macOS trust settings. Code: [`src/demo.lisp`](src/demo.lisp), [`plain/check.lisp`](plain/check.lisp). Output of the last run: [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/policy-to-lisp
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-policy-to-lisp")' \
  --eval '(harness-demos-policy-to-lisp:run-demos)' > demo-output.txt 2>&1
sbcl --noinform --non-interactive --no-userinit --no-sysinit --load plain/check.lisp >> demo-output.txt 2>&1
```

The second command loads nothing but the generated file: no ASDF, no cl-repo.

## Sections

1. **The generated function.** `(policy-to-lisp trust :function-name 'trust-rules::trust-decision)` gives one `defun`: a context check (since 0.8.0), a normalised fact list, one `cond` clause per rule in decision order, `values` of effect and rule id.
2. **Committed as a file.** Printed with `with-standard-io-syntax`, read back `equal`, compiled and loaded; six contexts decided (user deny beats admin trust beats the anchor, a 1024-bit RSA key is forbidden, no facts falls to the named default `not-an-anchor`).
3. **Agreement with `evaluate-policy`.** Every subset of 8 facts: **256 of 256** agree for the policy, **256 of 256** for the policy layered with an org layer (`:forbid-overrides`, revocation forbids, user trust without an anchor asks).
4. **Determinism.** The same policy read from sexp text with `load-policy` regenerates a form `equal` to the committed one, so a test can regenerate and diff.
5. **Failure path.** A rule on action `"git"` is outside the subset: `policy-compile-unsupported` with `policy-error-form` and `policy-error-reason`. The demo's handler invokes its own `use-evaluate-policy` restart, so the caller decides at run time instead (no function is defined). A keyword function name is a `type-error`.
6. **Cost.** One decision: about 0.1 µs by the generated defun, about 100 µs by `evaluate-policy` (SBCL, arm64).
7. **The relations a policy reads (0.8.0).** `(policy-relations trust)` → `("admin" "anchor" "key-bits" "user")`, per rule with `policy-rule-relations`, `"revoked"` added by the org layer, nothing for the named default. A caller that caches decisions asks again only when one of these changes: adding `(session-id 42)`, `(hostname "example.com")`, `(retries 3)` changes **0 of 256** decisions, adding `(user deny)` turns a permit into a forbid. `42` and a policy's name as a string are a `policy-error`; a string for a rule is a `type-error`.
8. **A bad fact, refused by both (0.8.0).** `((user nil))`, a character argument and a logic variable `?who`: `evaluate-policy` signals `policy-request-error`, the generated `defun` a `simple-error` with the same text (it cannot name policy-protocol's condition). Before 0.8.0 the defun read `nil` as the name `"nil"` and decided.
9. **A bare SBCL.** `ASDF`, `POLICY-PROTOCOL`, `LOGIC-PROTOCOL` are not packages there, and the committed file decides the same contexts.

## Found

- [policy-protocol#24](https://github.com/egao1980/policy-protocol/issues/24): the form holds SBCL base-strings, so the committed file has `#A((8) BASE-CHAR . "key-bits")`, which only SBCL reads.
- [policy-protocol#28](https://github.com/egao1980/policy-protocol/issues/28): 0.8.0 wrote `#\QUESTION_MARK` (SBCL's name for `#\?`) into the committed file. Fixed in 0.8.1.
