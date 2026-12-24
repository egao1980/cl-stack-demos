# File locks and mapped files

cl-stack-pathlib 0.25.0 (cl-stack-pathlib#52): advisory whole-file locks, as Python's `fcntl.flock` or Java's `FileChannel.lock`, and memory-mapped files as buffer-protocol buffers. 0.26.0 (cl-stack-pathlib#142): lock families, `:flock` (the default) and `:record` (`fcntl` record locks), on every Lisp.

## Run

```bash
cd harness/file-locks
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-file-locks")' \
  --eval '(harness-demos-file-locks:run-demos)' > demo-output.txt 2>&1
```

The cross-process step needs `python3` on PATH.

## What it shows

- **Locks in one image.** An exclusive lock makes a shared `lock-file :timeout 0` signal `file-lock-timeout` (a `path-error` with its mode and timeout). A handler releases the first lock and invokes the `retry` restart, so the second lock is taken. `unlock-file` answers T, then NIL. Two shared locks coexist; `with-file-lock` releases on `return-from`.
- **Locks across processes.** A python3 child holds `fcntl.flock(LOCK_EX)` for one second. `lock-file :timeout 0` times out; `lock-file :timeout 5` waits until the child exits and takes the lock.
- **Lock families.** `file-lock-families` answers `(:FLOCK :RECORD)` on the local filesystem; `file-lock-family` tells which one a lock has. A python3 child holds `fcntl.lockf` (a record lock): `lock-file :family :record :timeout 0` times out, `:timeout 5` waits for the child. Holding `:record` in this image, a `:flock` try shows what the OS does: they exclude on macOS and Windows, not on Linux.
- **Refused family.** A memory filesystem that takes `:record` only: `:family :flock` signals `file-lock-family-unavailable` (an `unsupported-operation`, with the family asked for and the ones available); a handler invokes `use-value :record` and the lock is taken with that family. An unknown family is a `type-error`.
- **Mapped files.** `with-mapped-file` with an unaligned offset gives a `:foreign` buffer over bytes 7..13; a store into a `:read` mapping signals `buffer-read-only-error`. A `:write` mapping changes the first five bytes, `sync-mapped-file` flushes them, and `read-bytes` sees them; the file size stays the same. A range past the end is a `path-error`; a missing file is `path-not-found`.

[Captured output](demo-output.txt).
