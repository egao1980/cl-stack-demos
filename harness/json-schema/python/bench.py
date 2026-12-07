"""Compile once, validate many with python-jsonschema: the order schema with
one valid and one invalid order (alternating).

uv run --with 'jsonschema[format]' python -I python/bench.py cases.json [n]
→ {"name": "python", "n", "ms", "us", "valid"}
"""
import json
import pathlib
import sys
import time

import jsonschema


def main(cases_file, n):
    root = pathlib.Path(cases_file).resolve().parent
    cases = json.loads(pathlib.Path(cases_file).read_text("utf-8"))
    order = next(g for g in cases["groups"] if g["id"] == "order")
    schema = json.loads((root / order["schema"]).read_text("utf-8"))
    pick = lambda i: next(x["data"] for x in order["instances"] if x["id"] == i)
    instances = [pick("company-pickup-ok"), pick("many-errors")]
    v = jsonschema.validators.validator_for(schema)(schema)
    for i in range(200):
        v.is_valid(instances[i % 2])
    t0 = time.perf_counter()
    valid = sum(1 for i in range(n) if v.is_valid(instances[i % 2]))
    ms = (time.perf_counter() - t0) * 1000
    print(json.dumps({"name": "python", "n": n, "ms": round(ms),
                      "us": round(ms * 1000 / n, 2), "valid": valid}))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 10000)
