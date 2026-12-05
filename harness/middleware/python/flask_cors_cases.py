"""The CORS cases of harness-demos-middleware, through Flask-CORS.

  uv run --with flask --with 'flask-cors>=6' python -I python/flask_cors_cases.py

Flask's test client, no server, no network. Prints one s-expression per case,
(:id "..." :status N :headers (("name" . "value") ...)), keeping only the
Access-Control-* and Vary headers (names lowercased, sorted). The demo reads
this output and compares it with what the CL server sent.
"""

import importlib.metadata
import re

from flask import Flask, make_response
from flask_cors import CORS

A = "https://a.example"
B = "https://b.example"
EVIL = "https://evil.example"
LISTED = {"origins": [A, B]}

# Config name (the CL server's path prefix) -> (Flask-CORS options, app variant).
CONFIGS = {
    "default": ({}, None),
    "listed": (LISTED, None),
    "one": ({"origins": A}, None),
    "expose": ({**LISTED, "expose_headers": ["X-Total", "X-Page"]}, None),
    "preflight": ({**LISTED, "methods": ["GET", "POST", "PUT"],
                   "allow_headers": ["Content-Type", "X-Token"], "max_age": 600}, None),
    "creds": ({**LISTED, "supports_credentials": True}, None),
    "creds-all": ({"supports_credentials": True}, None),
    "wildcard": ({"send_wildcard": True}, None),
    "wildcard-creds": ({"send_wildcard": True, "supports_credentials": True}, None),
    "vary": (LISTED, "vary"),
    "own-acao": (LISTED, "own-acao"),
    "pattern": ({"origins": [re.compile(r"https://[a-z]+\.trusted\.example")]}, None),
}

# id, config, method, request headers. Same ids and order as CASES in src/demo.lisp.
CASES = [
    ("get-default", "default", "GET", {"Origin": A}),
    ("get-listed", "listed", "GET", {"Origin": B}),
    ("get-refused", "listed", "GET", {"Origin": EVIL}),
    ("get-no-origin", "listed", "GET", {}),
    ("post-listed", "listed", "POST", {"Origin": A}),
    ("get-one-origin", "one", "GET", {"Origin": A}),
    ("get-expose", "expose", "GET", {"Origin": A}),
    ("preflight-ok", "preflight", "OPTIONS",
     {"Origin": A, "Access-Control-Request-Method": "PUT",
      "Access-Control-Request-Headers": "content-type, x-token"}),
    ("preflight-bad-method", "preflight", "OPTIONS",
     {"Origin": A, "Access-Control-Request-Method": "DELETE"}),
    ("preflight-bad-header", "preflight", "OPTIONS",
     {"Origin": A, "Access-Control-Request-Method": "POST",
      "Access-Control-Request-Headers": "x-token, x-other"}),
    ("preflight-refused", "preflight", "OPTIONS",
     {"Origin": EVIL, "Access-Control-Request-Method": "GET"}),
    ("options-plain", "preflight", "OPTIONS", {"Origin": A}),
    ("preflight-default", "default", "OPTIONS",
     {"Origin": A, "Access-Control-Request-Method": "DELETE",
      "Access-Control-Request-Headers": "X-Custom"}),
    ("get-creds", "creds", "GET", {"Origin": A}),
    ("get-creds-all", "creds-all", "GET", {"Origin": A}),
    ("preflight-creds-all", "creds-all", "OPTIONS",
     {"Origin": A, "Access-Control-Request-Method": "POST"}),
    ("get-wildcard", "wildcard", "GET", {"Origin": A}),
    ("preflight-wildcard", "wildcard", "OPTIONS",
     {"Origin": A, "Access-Control-Request-Method": "GET"}),
    ("get-wildcard-creds", "wildcard-creds", "GET", {"Origin": A}),
    ("get-vary", "vary", "GET", {"Origin": A}),
    ("get-own-acao", "own-acao", "GET", {"Origin": A}),
    ("get-pattern", "pattern", "GET", {"Origin": "https://api.trusted.example"}),
    ("get-pattern-refused", "pattern", "GET", {"Origin": "https://trusted.example.evil"}),
]


def make_app(options, variant):
    app = Flask(__name__)

    @app.route("/hello", methods=["GET", "POST", "PUT", "DELETE"])
    def hello():
        response = make_response("hi")
        if variant == "vary":
            response.headers["Vary"] = "Accept-Encoding"
        elif variant == "own-acao":
            response.headers["Access-Control-Allow-Origin"] = "https://app.example"
        return response

    CORS(app, **options)
    return app


def lisp_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    print(f'(:flask-cors {lisp_string(importlib.metadata.version("flask-cors"))}'
          f' :flask {lisp_string(importlib.metadata.version("flask"))})')
    for case_id, config, method, headers in CASES:
        options, variant = CONFIGS[config]
        try:
            app = make_app(options, variant)
        except ValueError as e:  # Flask-CORS refuses some option sets at setup
            message = " ".join(str(e).split())
            print(f"(:id {lisp_string(case_id)} :error {lisp_string(type(e).__name__ + ': ' + message)})")
            continue
        response = app.test_client().open("/hello", method=method, headers=headers)
        kept = sorted((name.lower(), value) for name, value in response.headers.items()
                      if name.lower().startswith("access-control-") or name.lower() == "vary")
        pairs = " ".join(f"({lisp_string(k)} . {lisp_string(v)})" for k, v in kept)
        print(f"(:id {lisp_string(case_id)} :status {response.status_code} :headers ({pairs}))")


if __name__ == "__main__":
    main()
