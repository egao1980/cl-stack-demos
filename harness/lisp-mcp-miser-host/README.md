# lisp-mcp hosted by Miser

`demo.py` starts two lisp-mcp servers, one hosted by [Miser](https://github.com/egao1980/miser) (branch `cl-stack`), one by SBCL. Each has its own port, state and cache in a temporary directory; a server already running on the machine is not touched. On each it uses both endpoints:

- `/code`: an outline, an edit of a file with non-ASCII text, a read outside the root (refused).
- `/image`: spawns an SBCL image, evaluates in it, opens the debugger on an error.
- 20 sessions at once, and a request without the token (401).

The replies of `/code` and the edited file must be the same from both hosts (the project root aside), or the demo exits 1.

```sh
LISP_MCP_VERSION=0.35.1 python3 harness/lisp-mcp-miser-host/demo.py /path/to/miser /path/to/lisp-workspace/scripts/lisp-mcp.sh
```

Needs macOS or Linux, Roswell with an SBCL, and the cl-repo client. Two first builds make it take a few minutes. See the [captured output](demo-output.txt) and [lisp-mcp #206](https://github.com/egao1980/lisp-mcp/issues/206).
