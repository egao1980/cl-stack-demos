"""Generate four completion scripts and try two Bash completions."""

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


with TemporaryDirectory() as work:
    for shell, registration in (
        ("bash", "complete -F"),
        ("zsh", "#compdef cl-repo"),
        ("fish", "complete -c"),
        ("powershell", "Register-ArgumentCompleter"),
    ):
        script = subprocess.check_output(["cl-repo", "completion", shell], text=True)
        if registration not in script or "--bump" not in script:
            raise SystemExit(f"Invalid {shell} script")
        Path(work, shell).write_text(script, encoding="utf-8")
        print(f"[ok] generated {shell} completion", flush=True)

    Path(work, "demo.lock").touch()
    subprocess.run(["bash", "--noprofile", "--norc", "-c", r"""
        source ./bash || exit 1
        read -r command option function_name program < <(complete -p cl-repo)
        [[ $option == -F ]] || exit 1
        COMP_WORDS=(cl-repo version --bump rev)
        COMP_CWORD=3
        "$function_name"
        [[ ${COMPREPLY[*]} == revision ]] || exit 1
        echo "[ok] version --bump rev -> ${COMPREPLY[0]}"
        COMP_WORDS=(cl-repo prune --lock demo.)
        "$function_name"
        [[ ${COMPREPLY[*]} == demo.lock ]] || exit 1
        echo "[ok] prune --lock demo. -> ${COMPREPLY[0]}"
    """], cwd=work, check=True)
