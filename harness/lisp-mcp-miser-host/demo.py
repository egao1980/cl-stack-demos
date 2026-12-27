#!/usr/bin/env python3
"""lisp-mcp hosted by Miser next to one hosted by SBCL (lisp-mcp#206).

Usage: demo.py MISER LAUNCHER
  MISER     absolute path of a miser executable
  LAUNCHER  lisp-mcp.sh of a github.com/egao1980/lisp-workspace checkout
Needs Roswell with an SBCL and, until the launcher defaults to it, LISP_MCP_VERSION=0.35.1. Both servers get their own port, state and cache in
a temporary directory; a server already running on this machine is not touched.
"""
import concurrent.futures, itertools, json, os, re, shutil, socket, subprocess, sys, tempfile, time, urllib.error, urllib.request

MISER, LAUNCHER = sys.argv[1:3]
TMP = os.path.realpath(tempfile.mkdtemp())
SOURCE = '(in-package :cl-user)\n\n(defun größe (x)\n  "Noten: 🎼"\n  (* x 2))\n\n(defun other () (größe 21))\n'


def clean(text):
    return re.sub(r"[ \t]+$", "", text.replace(TMP, "<tmp>").replace(MISER, "<miser>").replace(os.path.expanduser("~"), "~"), flags=re.M)


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Server:
    def __init__(self, name, host):
        self.name, self.port, self.dir = name, free_port(), f"{TMP}/{name}"
        self.root = f"{self.dir}/project"
        os.makedirs(self.root)
        with open(f"{self.root}/a.lisp", "w", encoding="utf-8", newline="") as f:
            f.write(SOURCE)
        self.env = dict(os.environ, LISP_MCP_HOST_LISP=host, LISP_MCP_PORT=str(self.port), LISP_MCP_ROOT=self.root, LISP_MCP_SERVER_ROOT=self.root,
                        LISP_MCP_STATE_DIR=f"{self.dir}/state", XDG_CACHE_HOME=f"{self.dir}/cache")

    def sh(self, *args):
        return subprocess.run([LAUNCHER, *args], env=self.env, cwd=self.root, capture_output=True, text=True)

    def start(self):
        built = self.sh("--build")
        if built.returncode:
            sys.exit(clean(built.stderr[-2000:]))
        self.sh("server", "start")
        self.headers = json.loads(self.sh("server", "headers").stdout)
        self.pid = open(f"{self.dir}/state/server.pid").read().strip()

    def rss(self):
        return int(subprocess.run(["ps", "-o", "rss=", "-p", self.pid], capture_output=True, text=True).stdout) // 1024


class Session:
    def __init__(self, server, endpoint):
        self.url, self.headers, self.ids = f"http://127.0.0.1:{server.port}/{endpoint}", dict(server.headers), itertools.count(1)
        self.headers.update({"Content-Type": "application/json", "Accept": "application/json, text/event-stream",
                             "MCP-Protocol-Version": "2025-06-18"})
        self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "demo", "version": "1"}})
        self.rpc("notifications/initialized")

    def rpc(self, method, params=None):
        body = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            body.update(id=next(self.ids), params=params)
        with urllib.request.urlopen(urllib.request.Request(self.url, json.dumps(body).encode(), self.headers), timeout=180) as r:
            self.headers["Mcp-Session-Id"] = r.headers.get("Mcp-Session-Id") or self.headers.get("Mcp-Session-Id")
            if params is None:
                return r.read()
            if "event-stream" not in (r.headers.get("Content-Type") or ""):
                return json.loads(r.read())
            for line in r:
                if line.startswith(b"data:") and line[5:].strip():
                    message = json.loads(line[5:])
                    if message.get("id") == body["id"]:
                        return message
        raise RuntimeError("the stream ended without a reply")

    def call(self, tool, **arguments):
        result = self.rpc("tools/call", {"name": tool, "arguments": arguments})["result"]
        return "\n".join(c.get("text", "") for c in result["content"])


def one_session(server):
    s = Session(server, "code")
    return all("größe" in s.call("source-read", path="a.lisp", locator="defun größe") for _ in range(5))


def main():
    servers = [Server("miser", MISER), Server("sbcl", "roswell")]
    outputs = {}
    try:
        for server in servers:
            print(f"== lisp-mcp hosted by {server.name}")
            server.start()
            print(f"   memory after the start: {server.rss()} MB")
            code, image = Session(server, "code"), Session(server, "image")
            replies = [code.call("source-outline", path="a.lisp"),
                       code.call("edit", edits=[dict(op="replace", path="a.lisp", locator="defun größe", code='(defun größe (x)\n  "Noten: 🎼, é"\n  (* x 3))')]),
                       code.call("source-read", path="/etc/hosts")]
            outputs[server.name] = ([r.replace(server.root, "<root>") for r in replies], open(f"{server.root}/a.lisp", "rb").read())
            for reply in replies:
                print("   /code ", clean(reply).splitlines()[0][:110])
            image.call("repl-spawn", name="demo")
            value = image.call("repl-eval", connection="demo", code="(list (lisp-implementation-type) (* 6 7))")
            print("   /image", clean(value).splitlines()[0][:110])
            print("   /image", clean(image.call("repl-eval", connection="demo", code="(car 42)")).splitlines()[0][:110])
            image.call("repl-disconnect", connection="demo")
            t0 = time.time()
            with concurrent.futures.ThreadPoolExecutor(20) as pool:
                good = sum(pool.map(one_session, [server] * 20))
            print(f"   20 sessions at once on /code: {good} fine, {time.time() - t0:.2f} s")
            try:
                urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{server.port}/code", b"{}", {"Content-Type": "application/json"}))
                print("   a request without the token was accepted")
            except urllib.error.HTTPError as e:
                print(f"   a request without the token: {e.code}")
        same = outputs["miser"] == outputs["sbcl"]
        print("== replies of /code and the edited file:", "the same from both hosts (project root replaced)" if same else "DIFFERENT")
        return 0 if same else 1
    finally:
        for server in servers:
            server.sh("server", "stop")
        shutil.rmtree(TMP, ignore_errors=True)


sys.exit(main())
