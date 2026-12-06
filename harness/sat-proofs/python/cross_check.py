"""python-sat cross-check for harness/sat-proofs.

Reads ../data/php-5-4.cnf and ../data/assume.cnf (written by sat-protocol's
WRITE-DIMACS), solves them with python-sat, and writes Glucose 3's DRAT proof
of PHP(5,4) to glucose-php-5-4.drat and a short report to pysat-output.txt.
The Lisp demo (section 9) prints the report and checks the proof.

Run from harness/sat-proofs:
  uv run --with python-sat python python/cross_check.py
"""
import pathlib

import pysat
from pysat.formula import CNF
from pysat.solvers import Glucose3, Minisat22

here = pathlib.Path(__file__).resolve().parent
data = here.parent / "data"
out = []

php = CNF(from_file=str(data / "php-5-4.cnf"))
with Glucose3(bootstrap_with=php.clauses, with_proof=True) as g:
    status = g.solve()
    proof = g.get_proof()
    stats = g.accum_stats()
(here / "glucose-php-5-4.drat").write_text("".join(line + "\n" for line in proof))
out.append(f"python-sat {pysat.__version__}")
out.append(f"php-5-4.cnf: {php.nv} vars, {len(php.clauses)} clauses")
out.append(f"  Glucose3 solve -> {'SAT' if status else 'UNSAT'}, "
           f"{stats['conflicts']} conflicts, {stats['decisions']} decisions")
out.append(f"  DRAT proof: {len(proof)} lines, "
           f"{sum(1 for l in proof if l.startswith('d '))} deletions -> glucose-php-5-4.drat")
with Minisat22(bootstrap_with=php.clauses) as m:
    out.append(f"  Minisat22 solve -> {'SAT' if m.solve() else 'UNSAT'}")

assume = CNF(from_file=str(data / "assume.cnf"))
with Minisat22(bootstrap_with=assume.clauses) as m:
    out.append(f"assume.cnf: {assume.nv} vars, {len(assume.clauses)} clauses")
    out.append(f"  Minisat22 solve -> {'SAT' if m.solve() else 'UNSAT'}")
    s = m.solve(assumptions=[1, -3])
    out.append(f"  Minisat22 solve(assumptions=[1, -3]) -> {'SAT' if s else 'UNSAT'}, "
               f"core {sorted(m.get_core(), key=abs)}")
    s = m.solve(assumptions=[1])
    model = m.get_model()
    out.append(f"  Minisat22 solve(assumptions=[1]) -> {'SAT' if s else 'UNSAT'}, model {model}")

text = "\n".join(out) + "\n"
(here / "pysat-output.txt").write_text(text)
print(text, end="")
