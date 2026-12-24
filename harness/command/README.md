# Command demo: declared commands, one declaration per operation

`harness-demos-command` uses **command-protocol 0.1.0** from GHCR on an item list with four commands (rename, delete, move, search). Each command is declared once; the demo then derives everything else from the declarations: what is enabled and why, a command line in both directions, a half-filled invocation, a run with its conditions and restarts. Enabling goes through one **policy-protocol 0.6.1** policy on **logic-backend-datalog 0.8.1**. Everything is in [`src/demo.lisp`](src/demo.lisp), and [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/command
cl-repo sync
cl-repo run -- ros +Q run -- --non-interactive --load run.lisp > demo-output.txt 2>&1
```

It needs Roswell with SBCL and `cl-repo`. There is no model, network or window, and it runs in about a second once the packages are installed. On Windows use `cl-repo.cmd`; [`run.lisp`](run.lisp) is a file because quoted `--eval` forms do not survive the `.cmd` hop.

## What each section shows

1. **One declaration per operation.** `define-command` with arguments in schema-protocol slot syntax, and two groups (`edit` includes `view`). The table is read back from the registry: external name, default label, effect, groups, shortcut, the offline rule (`block` for the destructive one), the arguments with `?` on optional ones. `search-items` has the external name `search`; `move-item` has an argument named `position` and no function.
2. **Enabled and disabled by one rule.** The policy `can-edit` has four rules: forbid in read-only mode, forbid `*-item` commands with nothing selected, ask before a destructive effect, permit while editing. `command-availability` is asked for every command in three contexts (facts `mode` and `selected-count`). The answer carries the rule's feedback as the reason. `explain-availability` prints why `rename-item` is greyed out in read-only mode: it is policy-protocol's own explanation, with the deciding rule and its condition. `search` names no rule and is always permitted. Then: a supplied argument reaches the policy as a fact; `command-dependencies` lists the relations the rule reads (`effect`, `mode`, `selected-count`), so a consumer asks again only when one of them changes; `available-commands` gives a palette without the forbidden commands, and one effect class of it.
3. **A command line, parsed and unparsed.** `parse-invocation` on six lines: positional, named in any order with a string coerced to an integer, parenthesised with bare words, upper case with a default left out, and two pending lines. Each prints the invocation, whether it is complete, and `unparse-invocation` (always named, in declaration order). Five lines are refused, each with its condition: too many values, `#.` (nothing is evaluated: the reader is sexp-protocol's `safe-read-sexp`), an unknown command, an unknown argument, a value that does not fit.
4. **A pending invocation, filled argument by argument.** `rename-item` alone parses to a pending invocation. The loop asks `next-argument`, tries an answer with `fits-argument-p`, and takes it with `supply-argument`: `"two"` and `""` do not fit and are asked again. The pending state is the list itself.
5. **Running, with conditions and restarts.** `run-command` on eight invocations:
   - a complete one, and one whose default reaches the function;
   - an incomplete one: `command-incomplete`, the handler invokes `supply-arguments`;
   - a bad value: `invalid-argument`, the handler calls `use-value` and the new value is checked again;
   - a destructive one: `command-needs-approval` with the policy's reason; one handler invokes `approve`, the next `deny`, which ends in `command-unavailable`;
   - **the failure path:** a command the rule forbids signals `command-unavailable` with the reason and offers no restart;
   - a command with no function: `command-not-runnable`.
6. **Declarations are data.** `ensure-command` adds `archive-item` at run time, with an argument named `count` (`cl:count` is untouched: declaring a command defines no function). The registry generation grows, the group shows the new command, a line of text runs it. A declaration with a duplicate argument is refused with `invalid-command-declaration`. `remove-command` takes the command away again.

## Rough edges found

- `unparse-invocation` writes a keyword value with its colon (`:mode :exact`), where the brief said the bare lower-case name. The colon keeps `:nil` apart from `nil`; the brief now says so.
- `parse-invocation` reports an unknown argument by its upper-case string (`"COLOUR"`), `validate-invocation` by keyword: [command-protocol#2](https://github.com/egao1980/command-protocol/issues/2).
