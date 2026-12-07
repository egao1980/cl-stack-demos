"""The demo's route table through Werkzeug's matcher (section 10 of the demo).

Run: uv run --with werkzeug python -I python/werkzeug_routes.py > python/werkzeug-output.txt
Templates use the router's {name:conv} form; they are rewritten to <conv:name>.
Request paths are raw (percent-encoded); Werkzeug gets them decoded, as WSGI does.
Each line has the same shape as the Lisp side's (src/werkzeug.lisp).
"""
import datetime
import re
import uuid
from importlib.metadata import version
from urllib.parse import unquote

from werkzeug.exceptions import MethodNotAllowed, NotFound
from werkzeug.routing import (BaseConverter, EndpointPrefix, Map, RequestRedirect,
                              Rule, Submount, ValidationError)


class DateConverter(BaseConverter):
    """YYYY-MM-DD → datetime.date; a bad date is a non-match (the Lisp DAY converter)."""
    regex = r"\d{4}-\d{2}-\d{2}"
    weight = 50

    def to_python(self, value):
        try:
            return datetime.date.fromisoformat(value)
        except ValueError:
            raise ValidationError()

    def to_url(self, value):
        return value.isoformat()


ROUTES = [
    ("index", ["GET"], "/"),
    ("users", ["GET", "POST"], "/users/"),
    ("user_new", ["GET"], "/users/new"),
    ("user", ["GET"], "/users/{id:int}"),
    ("user_put", ["PUT"], "/users/{id:int}"),
    ("user_by_name", ["GET"], "/users/{name}"),
    ("user_posts", ["GET"], "/users/{id:int}/posts"),
    ("user_tab", ["GET"], "/users/{name}/tab"),
    ("file", ["GET"], "/files/{p:path}"),
    ("file_meta", ["GET"], "/files/{p:path}/meta"),
    ("price", ["GET"], "/price/{x:float}"),
    ("item", ["GET", "DELETE"], "/items/{u:uuid}"),
    ("about", ["GET"], "/about"),
    ("archive_day", ["GET"], "/archive/{d:date}"),
    ("archive_slug", ["GET"], "/archive/{slug}"),
]

# Mounted under /admin with the endpoint prefix "admin:" (the Lisp namespace).
ADMIN = [
    ("stats", ["GET"], "/stats"),
    ("report", ["GET"], "/reports/{year:int}"),
]

REQUESTS = [
    ("GET", "/"), ("HEAD", "/"), ("POST", "/"),
    ("GET", "/users/"), ("POST", "/users/"), ("GET", "/users"), ("GET", "/users?page=2"),
    ("GET", "/users/new"), ("GET", "/users/42"), ("GET", "/users/007"),
    ("PUT", "/users/42"), ("DELETE", "/users/42"), ("PUT", "/users/bob"),
    ("GET", "/users/bob"), ("GET", "/users/-1"), ("GET", "/users/42/"),
    ("GET", "/users/42/posts"), ("GET", "/users/bob/posts"), ("GET", "/users/42/tab"),
    ("GET", "/users/a%20b"), ("GET", "/users/caf%C3%A9"),
    ("GET", "/users/a%2Fb"), ("GET", "/users/a%2Fb/tab"), ("GET", "/users/%ZZ"),
    ("GET", "/files/a"), ("GET", "/files/a/b/c"), ("GET", "/files/a%2Fb"),
    ("GET", "/files/a/meta"), ("GET", "/files/a/b/meta"), ("GET", "/files/a/meta/meta"),
    ("GET", "/files"), ("GET", "/files/"),
    ("GET", "/price/1.5"), ("GET", "/price/10.25"), ("GET", "/price/1"), ("GET", "/price/-1.5"),
    ("GET", "/items/0F14D0AB-9605-4A62-A9E4-5ED26688389B"),
    ("DELETE", "/items/0f14d0ab-9605-4a62-a9e4-5ed26688389b"),
    ("POST", "/items/0f14d0ab-9605-4a62-a9e4-5ed26688389b"),
    ("GET", "/items/not-a-uuid"),
    ("GET", "/about"), ("GET", "/about/"), ("OPTIONS", "/about"),
    ("GET", "/archive/2026-12-07"), ("GET", "/archive/2026-13-45"), ("GET", "/archive/latest"),
    ("GET", "/admin/stats"), ("POST", "/admin/stats"), ("GET", "/admin/reports/2026"),
    ("GET", "/admin/reports/x"), ("GET", "/nope"),
]

BUILDS = [
    ("index", {}), ("index", {"q": "x y"}), ("users", {}),
    ("user", {"id": 42}), ("user_by_name", {"name": "a b"}),
    ("user_by_name", {"name": "café"}), ("user_by_name", {"name": "a/b"}),
    ("user_posts", {"id": 7, "page": "2"}),
    ("file", {"p": "a/b c"}), ("price", {"x": 1.5}),
    ("item", {"u": "0f14d0ab-9605-4a62-a9e4-5ed26688389b"}),
    ("archive_day", {"d": datetime.date(2026, 12, 7)}),
    ("admin:stats", {}), ("admin:report", {"year": 2026, "format": "csv"}),
]


def wz(template):
    return re.sub(r"\{(\w+):(\w+)\}", r"<\2:\1>", re.sub(r"\{(\w+)\}", r"<\1>", template))


def show(v):
    if isinstance(v, bool):
        raise TypeError(v)
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, (uuid.UUID, datetime.date)):
        return str(v)
    if isinstance(v, str):
        return '"' + v + '"'
    raise TypeError(v)


def params(args):
    return "".join(f" {k}={show(v)}" for k, v in sorted(args.items()))


def rules(routes):
    return [Rule(wz(t), endpoint=n, methods=ms) for n, ms, t in routes]


def main():
    m = Map(rules(ROUTES) + [Submount("/admin", [EndpointPrefix("admin:", rules(ADMIN))])],
            converters={"date": DateConverter})
    a = m.bind("h")
    print(f"werkzeug {version('werkzeug')}")
    for meth, raw in REQUESTS:
        path, _, query = raw.partition("?")
        try:
            ep, args = a.match(unquote(path), method=meth, query_args=query)
            out = f"match {ep}{params(args)}"
        except RequestRedirect as e:
            out = f"308 {e.new_url.removeprefix('http://h')}"
        except MethodNotAllowed as e:
            out = f"405 {', '.join(sorted(e.valid_methods))}"
        except NotFound:
            out = "404"
        print(f"{meth} {raw} -> {out}")
    for name, args in BUILDS:
        print(f"build {name}{params(args)} -> {a.build(name, args)}")


if __name__ == "__main__":
    main()
