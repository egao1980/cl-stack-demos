"""Show what cl-repo says about arguments a command would ignore."""

from pathlib import Path
import shlex
import subprocess
from tempfile import TemporaryDirectory

# (arguments, words the message must hold); each must exit 2 and do nothing.
REFUSED = [
    (["test", "--system", "my-lib", "--lisp ccl-bin"], ["--lisp and its value"]),
    (["test", "--lips", "ccl-bin"], ["--lips", "--lisp?"]),
    (["test", "my-lib", "coverage"], ["coverage", "--coverage?"]),
    (["sync", "--coverage"], ["--coverage", "It takes"]),
    (["test", "--system"], ["--system needs a value"]),
    (["lock", "my-lib"], ["my-lib", "no name"]),
]


def cl_repo(arguments, directory):
    return subprocess.run(["cl-repo", *arguments], cwd=directory, text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)


with TemporaryDirectory() as work:
    Path(work, "my-lib.asd").write_text('(defsystem "my-lib")\n', encoding="ascii")
    for arguments, words in REFUSED:
        result = cl_repo(arguments, work)
        message = next((line for line in result.stdout.splitlines()
                        if line.startswith("Error:")), result.stdout)
        print(f"$ cl-repo {shlex.join(arguments)}\n{message}\n[exit {result.returncode}]\n")
        if result.returncode != 2 or not all(word in message for word in words):
            raise SystemExit("Unexpected result")
    # What follows -- belongs to the other program.
    result = cl_repo(["run", "--", "echo", "--lips"], work)
    print(f"$ cl-repo run -- echo --lips\n{result.stdout.splitlines()[-1]}\n[exit {result.returncode}]\n")
    if result.returncode != 0 or "--lips" not in result.stdout:
        raise SystemExit("Unexpected result")
print("[ok] every ignored argument was refused with exit 2")
