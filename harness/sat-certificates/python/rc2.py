"""Optimum of each WCNF file with python-sat's RC2 (MaxSAT).

Usage: uv run --with python-sat python rc2.py FILE.wcnf ...
Prints one line per file: its name, the optimum cost, and the cost
recomputed from RC2's model over the soft clauses.
"""
import os
import sys

from pysat.examples.rc2 import RC2
from pysat.formula import WCNF


def main(paths):
    for path in paths:
        wcnf = WCNF(from_file=path)
        with RC2(wcnf) as rc2:
            model = rc2.compute()
            if model is None:
                print(os.path.basename(path), "UNSAT", "-")
                continue
            true = set(lit for lit in model if lit > 0)
            value = lambda lit: (lit in true) if lit > 0 else (-lit not in true)
            recomputed = sum(w for clause, w in zip(wcnf.soft, wcnf.wght)
                             if not any(value(l) for l in clause))
            print(os.path.basename(path), rc2.cost, recomputed)


if __name__ == "__main__":
    main(sys.argv[1:])
