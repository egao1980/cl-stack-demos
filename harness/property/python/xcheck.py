"""Hypothesis side of the harness-demos-property cross-check.

Same strategies and the same buggy code as src/demo.lisp. hypothesis.find
returns the shrunk minimum. Prints one s-expression for the Lisp side:
  ("<hypothesis version>" ("<case>" <minimal value>) ...)
Run: uv run --no-project --with hypothesis python -I python/xcheck.py
"""
import math
from random import Random

import hypothesis
from hypothesis import find, settings, strategies as st

SETTINGS = settings(database=None, max_examples=10_000)


def rle_encode(s):
    """"aaab" -> "3a1b"."""
    out, i = [], 0
    while i < len(s):
        j = i
        while j < len(s) and s[j] == s[i]:
            j += 1
        out.append(f"{j - i}{s[i]}")
        i = j
    return "".join(out)


def rle_decode_buggy(code):
    """Bug: reads one digit per count, so runs of 10 or more break."""
    out, i = [], 0
    while i < len(code):
        n = int(code[i])
        out.append(code[i + 1] * n)
        i += 2
    return "".join(out)


def merge_buggy(a, b):
    """Bug: on a tie it keeps one copy and drops the other."""
    out, i, j = [], 0, 0
    while i < len(a) and j < len(b):
        if a[i] < b[j]:
            out.append(a[i]); i += 1
        elif b[j] < a[i]:
            out.append(b[j]); j += 1
        else:
            out.append(a[i]); i += 1; j += 1
    return out + a[i:] + b[j:]


def rle_fails(s):
    try:
        return rle_decode_buggy(rle_encode(s)) != s
    except Exception:
        return True


CASES = [
    ("int-lt-1000", st.integers(), lambda x: x >= 1000),
    ("sum-lt-1000", st.lists(st.integers(min_value=0)), lambda l: sum(l) >= 1000),
    ("string-no-a", st.text(), lambda s: "a" in s),
    ("float-lt-1.5", st.floats(allow_nan=False, allow_infinity=False),
     lambda x: x >= 1.5),
    ("list-len-lt-3", st.lists(st.integers()), lambda l: len(l) >= 3),
    ("pair-ordered", st.tuples(st.integers(), st.integers()),
     lambda t: t[0] > t[1]),
    ("rle-roundtrip", st.text(alphabet="ab"), rle_fails),
    ("merge-sorted", st.tuples(st.lists(st.integers()), st.lists(st.integers())),
     lambda t: merge_buggy(sorted(t[0]), sorted(t[1])) != sorted(t[0] + t[1])),
    ("error-above-10", st.integers(), lambda x: x > 10),
    # 9b: equal values that must shrink together (egao1980/cl-stack#606)
    ("equal-pair-ge-5", st.lists(st.integers(0, 100)),
     lambda l: len(l) == 2 and l[0] == l[1] and l[0] >= 5),
    ("run-of-3", st.text(alphabet="ab"), lambda s: "aaa" in s or "bbb" in s),
]


def sexp(v):
    if isinstance(v, bool):
        return "t" if v else "nil"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        assert math.isfinite(v)
        r = repr(v)
        return r.replace("e", "d") if "e" in r else r + "d0"
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(v, (list, tuple)):
        return "(" + " ".join(sexp(e) for e in v) + ")"
    raise TypeError(v)


def main():
    rows = []
    for name, strategy, counterexample in CASES:
        value = find(strategy, counterexample, settings=SETTINGS, random=Random(0))
        rows.append(f'("{name}" {sexp(value)})')
    print(f'("{hypothesis.__version__}" ' + " ".join(rows) + ")")


if __name__ == "__main__":
    main()
