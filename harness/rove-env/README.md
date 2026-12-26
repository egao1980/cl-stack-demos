# Environment variables for a test run: rove :env and cl-stack-rove

`harness-demos-rove-env` runs one suite with `:env '(("DEMO_GREETING" . "hello"))` on **rove 0.16.1**, first with Rove alone, then with **[cl-stack-rove](https://github.com/egao1980/cl-stack-rove) 0.1.0** loaded. The suite looks at the variable in its own process and in a child process.

- SBCL: passes both times. Rove sets the variable with what SBCL offers.
- ABCL: Rove alone signals `rove:environment-setter-missing`, whose message says that `rove:*environment-setter*` can supply a function. After `(asdf:load-system "cl-stack-rove")` the same call passes.

## Run

```bash
cd harness/rove-env
./run.sh > demo-output.txt
```

Needs Roswell with `sbcl-bin` and `abcl-bin`, `cl-repo`, and `env` on PATH (not for Windows). A run exits 1 when a result is not the expected one. [`demo-output.txt`](demo-output.txt) has both Lisps, without the compiler's lines.
