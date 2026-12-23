"""Exercise cl-repo lint in a temporary source directory."""

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def lint(root, *options, missing=False):
    result = subprocess.run(
        ["cl-repo", "lint", *options], cwd=root, text=True,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    should_fail = missing and "--strict" in options
    if (result.returncode != 0) != should_fail or ("bin/greet" in result.stdout) != missing:
        raise SystemExit(f"Unexpected lint result ({result.returncode})\n{result.stdout}")


if os.name != "posix":
    raise SystemExit("Run on a POSIX host to test executable bits.")

with TemporaryDirectory() as work:
    greet = Path(work, "bin", "greet")
    greet.parent.mkdir()
    greet.write_text("#!/bin/sh\necho hello\n", encoding="ascii")
    greet.chmod(0o755)
    lint(work, missing=True)
    print("[ok] lint warned about bin/greet and exited successfully")
    lint(work, "--strict", missing=True)
    print("[ok] strict mode rejected the missing Windows launcher")
    greet.with_suffix(".cmd").write_bytes(b"@echo hello\r\n")
    lint(work, "--strict")
    print("[ok] strict mode accepted bin/greet.cmd alongside bin/greet")
