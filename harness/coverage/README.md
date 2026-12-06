# Coverage: `cl-repo test --coverage`

`harness-demos-coverage` shows the coverage options of `cl-repo test` in the cl-repo client **0.28.0** ([cl-repository#320](https://github.com/egao1980/cl-repository/issues/320)). The test image compiles the project's own code with sb-cover (SBCL 2.6+). Test systems and dependencies stay uninstrumented. The client prints expression, branch and line coverage per file and in total.

The project under test is [`sample/`](sample/), a tiny library with a Rove test system:

- `grade`: four branches, each with a test.
- `safe-ratio`: tested, but never with a zero divisor, so its `nil` branch is never taken.
- `grade-label`: no test at all.

[`python/grades.py`](python/grades.py) is the same module in Python, with the same tests in [`python/test_grades.py`](python/test_grades.py), for coverage.py.

The demo runs each `cl-repo test` in `sample/` as a child process, one at a time. [`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut. The HTML report goes to a temporary directory and is not committed.

## Run

```bash
cd harness/coverage
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-coverage")' \
  --eval '(harness-demos-coverage:run-demos)' > demo-output.txt 2>&1
```

Needs cl-repo 0.28.0 or newer, SBCL 2.6+, and [uv](https://docs.astral.sh/uv/) for section 6. About 40 s. Section 1 empties `~/.cache/common-lisp/cl-repo-coverage/`, the fasl root that `--coverage` keeps for itself (cl-repo's shared fasl root is not touched). `run-demos` returns true when every check passes.

## What each section shows

1. **The table.** `cl-repo test --coverage` on an empty coverage fasl root, as on a first run or in CI: Rove's output, then one row for `src/grades.lisp` and the total.
2. **Warm.** The same command again. Expressions 24/29 (82.8%), branches 7/8, lines 17/22. The cold run in section 1 gave 21/29 and 11/22, see below.
3. **`--coverage-min`.** `--coverage-min 90` prints the table, then `Error: cl-repo: expression coverage 82.8% is under the minimum 90.0%`, exit 1. `--coverage-min 80` exits 0. `--coverage-min 150` is refused (a percent from 0 to 100).
4. **`--coverage-html` and `--coverage-lcov`.** Both written; the HTML file names are listed. The LCOV file summed up: 22 `DA` lines, 17 run; the 5 never run are `grade-label`'s body. The `BA` lines show the branch `safe-ratio` never takes (`BA:17,1`). Line 18 (that branch's `nil`) still reads as run in `DA`: a constant has no code of its own. The branch and expression counts catch it.
5. **`coverage-below-minimum` from Lisp.** The client's own module `cl-repository-client/coverage`, loaded from the client tree this `cl-repo` runs (`CL_REPOSITORY_CLIENT_DIR`). `read-lcov` on the section 4 file, `print-coverage-summary`, `coverage-metric` (the line metric, 77.27%: an LCOV file has no expression counts). `check-coverage-minimum records 90` under `handler-bind` signals `coverage-below-minimum` (an `error`; its percent, minimum and metric printed). The handler invokes `continue` ("Accept the coverage.") and the call returns the percent. Without a handler it is an error, which the CLI turns into exit 1. 75 passes without a signal. No data counts as under the minimum.
6. **coverage.py 7.18.0** (`uv run --with coverage==7.18.0`, `--branch`) on `python/grades.py`. `coverage report -m`: 14 statements, 2 missed (21 `return None`, 29 `grade_label`'s body), 8 branches, 1 partial, 86%. Its LCOV is read with the same `read-lcov`, side by side with the Lisp one:

   | | cl-repo (sb-cover) | coverage.py |
   |---|---|---|
   | lines (Python: statements) | 17/22, 77.3% | 12/14, 85.7% |
   | branches | 7/8, 87.5% | 7/8, 87.5% |
   | expressions | 24/29, 82.8% | - |
   | never run | `safe-ratio`'s `nil` branch, `grade-label` | `safe_ratio`'s `None`, `grade_label` |

   The branches agree. The line counts differ in kind: a Lisp line counts every line a form spans (`grade-label`'s `case` is 5 lines); coverage.py counts statements (its dict lookup is 1).

## Found

- [cl-repository#342](https://github.com/egao1980/cl-repository/issues/342): **the numbers depend on the coverage fasl root.** Cold (first run, every CI run): 21/29 expressions, 11/22 lines. Warm: 24/29, 17/22. On a cold root the forms that run only at load time (the `defpackage`, `grade-label`'s `defun` line) read as not run. Branches agree. Compiling rove in the same image seems to drop those marks before the report. `--coverage-min` in CI sees the lower number.
- [cl-repository#343](https://github.com/egao1980/cl-repository/issues/343): **`print-coverage-summary`'s header shifts** when there are no expression counts (section 5). The header says `expressions  branches`, the columns are branches and lines. The CLI path has expression counts and prints the right header.
