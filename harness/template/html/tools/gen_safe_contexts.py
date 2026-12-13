"""Jinja 3.1.6 output for section 10 of src/demo.lisp (safe values by
context), recorded once with autoescape on:

    uv run --with 'jinja2==3.1.6' python -I tools/gen_safe_contexts.py > safe-contexts-expected.sexp

One form per render: ((CASE POSITION) . OUTPUT). Data and catalog are the
ones in src/demo.lisp.
"""
import jinja2
from markupsafe import Markup

USER = "\"><script>alert('x')</script>"
X = "Say \"hi\" & 'bye' <b>"
CATALOG = {"Hi <b>%(n)s</b>": "Hallo <b>%(n)s</b>",
           "Say %(n)s": "Sag \"%(n)s\""}

DATA = {"user": USER, "x": X,
        "m": Markup("Tom &amp; Jerry: "),
        "s": Markup("<em onmouseover=\"x\">hi</em>")}

CASES = [("i18n", "_('Hi <b>%(n)s</b>', n=user)"),
         ("e", "x|e"),
         ("concat", "m ~ x"),
         ("hand-built", "s"),
         ("quote", "_('Say %(n)s', n=user)")]

env = jinja2.Environment(autoescape=True, extensions=["jinja2.ext.i18n"])
env.install_gettext_callables(lambda s: CATALOG.get(s, s),
                              lambda s, p, n: CATALOG.get(s, s) if n == 1 else p,
                              newstyle=True)


def sexp(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


for name, expr in CASES:
    for pos, src in (("text", "<p>{{ %s }}</p>"), ("attribute", "<p title=\"{{ %s }}\">x</p>")):
        out = env.from_string(src % expr).render(DATA)
        print(f"((\"{name}\" :{pos}) . {sexp(out)})")
