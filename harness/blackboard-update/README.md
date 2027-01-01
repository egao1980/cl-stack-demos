# A board several writers share

blackboard-protocol 0.6.0 adds `update-sections`: a function reads, writes and
removes several sections while the board's lock is held, and its writes are
committed together or not at all. The demo has four parts.

1. **Four workers take tasks from one queue.** Each take moves a task from
   `:queue` to `:running` in one update. All 200 tasks are taken once, and the
   watcher on both sections always gets a context in which they add up to 200.
2. **An update that fails changes nothing.** The function writes the ledger,
   then signals an error on the balance: neither section changes.
3. **A gate sees every write before it commits.**
   `add-section-write-interceptor` registers a function that gets the board
   and the list of `section-change` objects of each update. Here it lets only
   the owner write `:space/...` sections. An agent's update that touches
   `:space/manifest` is refused with `section-write-refused`, and the other
   section that update wrote stays as it was.
4. **A workspace merges as one update.** The parent's watcher on two merged
   sections fires once. The plan changed on both sides, so
   `:fail-on-conflict` signals `workspace-merge-conflict`; the handler runs
   outside the board's lock, reads the board and answers with the `use-value`
   restart.

Run from this directory with the cl-repo client.

```bash
cl-repo sync
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-blackboard-update")' \
  --eval '(harness-demos-blackboard-update:run-demos)'
```

The [captured output](demo-output.txt) is from the published 0.6.0.
