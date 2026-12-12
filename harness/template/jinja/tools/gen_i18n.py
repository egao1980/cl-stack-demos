"""Expected outputs of the i18n section of src/i18n.lisp, recorded once with
Jinja 3.1.6 (jinja2.ext.i18n, newstyle gettext, sandboxed):

    uv run --with 'jinja2==3.1.6' python -I tools/gen_i18n.py > i18n-expected.sexp

One form per render: ((LOCALE COUNT) . OUTPUT).

Catalogs and the page are the ones in src/i18n.lisp.
"""
import jinja2.ext, jinja2.sandbox

PAGE = """<title>{% trans "page" %}Shop{% endtrans %}</title>
<h1>{% trans user=name %}Welcome, {{ user }}!{% endtrans %}</h1>
<p>{% trans count=items|length %}You have {{ count }} item in your cart.{% pluralize %}You have {{ count }} items in your cart.{% endtrans %}</p>
<button>{{ pgettext('verb', 'Order') }}</button> <span>{{ pgettext('noun', 'Order') }} #{{ order }}</span>
<p>{{ _('Thanks for shopping!') }}</p>"""

CATALOGS = {
    "de": ({("page", "Shop"): "Laden",
            (None, "Welcome, %(user)s!"): "Willkommen, %(user)s!",
            (None, "You have %(count)s item in your cart."): ["Sie haben %(count)s Position im Warenkorb.", "Sie haben %(count)s Positionen im Warenkorb."],
            ("verb", "Order"): "Bestellen",
            ("noun", "Order"): "Bestellung",
            (None, "Thanks for shopping!"): "Danke für Ihren Einkauf!"},
           lambda n: 0 if n == 1 else 1),
    "ru": ({("page", "Shop"): "Магазин",
            (None, "Welcome, %(user)s!"): "Добро пожаловать, %(user)s!",
            (None, "You have %(count)s item in your cart."): ["В корзине %(count)s товар.", "В корзине %(count)s товара.", "В корзине %(count)s товаров."],
            ("verb", "Order"): "Заказать",
            ("noun", "Order"): "Заказ"},
           lambda n: 0 if n % 10 == 1 and n % 100 != 11 else 1 if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14 else 2),
}


class T:
    def __init__(self, loc):
        self.m, self.p = CATALOGS[loc]
    def _g(self, c, s, n=None):
        v = self.m.get((c, s))
        if isinstance(v, list):
            return v[min(self.p(n), len(v) - 1)] if n is not None else v[0]
        return v
    def gettext(self, s): return self._g(None, s) or s
    def ngettext(self, s, p, n): return self._g(None, s, n) or (s if n == 1 else p)
    def pgettext(self, c, s): return self._g(c, s) or s
    def npgettext(self, c, s, p, n): return self._g(c, s, n) or (s if n == 1 else p)


for loc in ("de", "ru"):
    env = jinja2.sandbox.SandboxedEnvironment(extensions=["jinja2.ext.i18n"])
    env.install_gettext_translations(T(loc), newstyle=True)
    t = env.from_string(PAGE)
    for n in (1, 3, 5, 21):
        r = t.render(name="Ada", items=list(range(n)), order=42)
        print(f'(("{loc}" {n}) . "' + r.replace("\\", "\\\\").replace('"', '\\"') + '")')
