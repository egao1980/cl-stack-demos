# Git remotes demo: clone, fetch, push

`harness-demos-git-remotes` shows **revision-backend-git 0.7.0** remotes from GHCR ([revision-backend-git#13](https://github.com/egao1980/revision-backend-git/issues/13), brief: [revision-backend-git.md § Remotes](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/revision-backend-git.md#remotes-060)).

The scene: Alice and Bob share a bare repository reached over `file://`. The seed history and local commits are made with the git CLI; everything that talks to the remote goes through `clone-repository`, `fetch-remote` and `push-remote`.

Every result is checked (18 checks); the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). Output of one run: [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/git-remotes
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-git-remotes")' \
  --eval '(uiop:quit (if (harness-demos-git-remotes:run-demos) 0 1))' > demo-output.txt 2>&1
```

Needs git 2.56 or later. No network; a run takes a few seconds.

## What each section shows

1. **clone-repository.** A working clone with a `:progress` callback (`Counting` / `Compressing` / `Receiving objects`, done = total at the end); a `:bare t :depth 1` mirror holding one commit.
2. **push-remote.** Bob's commit pushed: one `remote-update`, `:fast-forward`, OLD = the remote's id before the push. The same push again is `:up-to-date`; `main:refs/heads/release` is `:new` with OLD NIL.
3. **fetch-remote.** Alice fetches: `origin/main` fast-forwards, `origin/release` is new. A second fetch is NIL. Bob deletes `release` (`:deleted`); `:prune t` lists the pruned tracking ref.
4. **push-rejected.** Alice's main diverged. The push signals `push-rejected` (a `revision-error`; remote, ref, reason `"non-fast-forward"`), no `force` restart on a store without `:permit-force`, the remote unchanged. A store with `:permit-force` for `main`: the handler invokes `rev:force`, the retry runs under `--force-with-lease` on the id `ls-remote` saw, and the ref comes back `:forced`.
   Without the permit `+main` and `:main` are refused the same way ([revision-backend-git#20](https://github.com/egao1980/revision-backend-git/issues/20)); Bob's store is permitted to delete `release` only.
5. **Failure paths.** An unknown remote signals `git-command-error`; empty `:refspecs` is a `type-error` before any git command.

## Issues found

- Fixed in 0.7.0: a `+main` refspec forced without the `permit-force-p` gate: [revision-backend-git#20](https://github.com/egao1980/revision-backend-git/issues/20).
- `:progress` runs after git exits, not live: [revision-backend-git#21](https://github.com/egao1980/revision-backend-git/issues/21).
