"""The demo's cases (../cases.json) through python-jsonschema.

uv run --with 'jsonschema[format]' python -I python/check.py cases.json
→ one JSON object per run on stdout: {"id": "order/person-ok", "python": true}
A value is true / false, or "error: …" when the schema was refused.
"""
import json
import pathlib
import sys

import jsonschema
from referencing import Registry, Resource
from referencing.jsonschema import specification_with

DIALECTS = {
    "2020-12": "https://json-schema.org/draft/2020-12/schema",
    "2019-09": "https://json-schema.org/draft/2019-09/schema",
    "draft-07": "http://json-schema.org/draft-07/schema#",
    "draft-04": "http://json-schema.org/draft-04/schema#",
}


def short(e):
    return "error: " + str(e).splitlines()[0][:90]


def main(cases_file):
    root = pathlib.Path(cases_file).resolve().parent
    cases = json.loads(pathlib.Path(cases_file).read_text("utf-8"))
    read = lambda p: json.loads((root / p).read_text("utf-8"))
    for g in cases["groups"]:
        schema = read(g["schema"]) if isinstance(g["schema"], str) else g["schema"]
        for draft in g.get("drafts", [None]):
            dialect = DIALECTS[draft] if draft else schema.get("$schema", DIALECTS["2020-12"])
            cls = jsonschema.validators.validator_for({"$schema": dialect})
            spec = specification_with(dialect)
            registry = Registry().with_resources(
                (uri, Resource.from_contents(read(f), default_specification=spec))
                for uri, f in g.get("registry", {}).items())
            for fmt in g.get("format", [False]):
                try:
                    cls.check_schema(schema)
                    v = cls(schema, registry=registry,
                            format_checker=cls.FORMAT_CHECKER if fmt else None)
                except Exception as e:  # noqa: BLE001 - reported, not raised
                    v = e
                for inst in g["instances"]:
                    rid = f"{g['id']}/{inst['id']}"
                    if "drafts" in g:
                        rid += f"@{draft}"
                    if "format" in g:
                        rid += " on" if fmt else " off"
                    if isinstance(v, Exception):
                        res = short(v)
                    else:
                        try:
                            res = v.is_valid(inst["data"])
                        except Exception as e:  # noqa: BLE001
                            res = short(e)
                    print(json.dumps({"id": rid, "python": res}, ensure_ascii=False))


if __name__ == "__main__":
    main(sys.argv[1])
