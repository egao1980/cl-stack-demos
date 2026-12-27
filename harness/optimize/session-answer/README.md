# Judge the answer a session shows

`harness-demos-optimize-session-answer` shows `session-solution` of **optimize-protocol 0.12.0** ([optimize-protocol#21](https://github.com/egao1980/optimize-protocol/issues/21)) on the Cassowary and simplex backends.

A layout can have several answers that are equally good. A session shows one of them, and solving its problem again may give another. The acceptance criteria take a solution, so before 0.12.0 a session's own answer could not be judged.

## Run

```bash
cd harness/optimize/session-answer
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-optimize-session-answer")' \
  --eval '(uiop:quit (if (harness-demos-optimize-session-answer:run-demos) 0 1))' > demo-output.txt 2>&1
```

[`demo-output.txt`](demo-output.txt) is from the published packages, macOS arm64, SBCL 2.6.11, without the compiler's lines.

## What each section shows

1. **The answer on the screen, judged.** Two panels fill a window. After a drag the right panel has all of it on the screen; a second solve gives it nothing. "The right panel is at least 30 wide" fails for the second solve and holds for `session-solution`.
2. **A change.** After `add-constraint` there is no answer until the next `update`: `session-solution` is `NIL`.
3. **An impossible layout.** The session on the simplex backend keeps the certificate of its solve, and `check-certificate` accepts it.

## Issues found

None.
