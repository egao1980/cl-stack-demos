#!/usr/bin/env bash
# Saved client image (cl-repository#535): cl-repo starts a saved SBCL
# executable of the loaded client. Needs cl-repo 0.37.0+ on PATH, SBCL as
# Roswell's default Lisp, POSIX host. Images go to a temporary root.
set -uo pipefail

root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
export CL_REPO_IMAGE_DIR="$root"

clean() { sed -e "s|$root|<tmp>|g" -e "s|$HOME|~|g"; }
secs() { # seconds of one run, output on stdout/stderr kept
  local t0 t1; t0=$(perl -MTime::HiRes=time -e 'printf "%.2f", time')
  "$@"; local rc=$?
  t1=$(perl -MTime::HiRes=time -e 'printf "%.2f", time')
  echo "  exit $rc, $(perl -e "printf '%.2f', $t1 - $t0") s"
}

echo "== 1. first run: builds the image (once per client and Lisp)"
secs cl-repo --version 2>&1 | clean
image="$(find "$root" -name cl-repo -type f -perm -u+x | head -1)"
[[ -x "$image" ]] || { echo "no image built"; exit 1; }
echo "  image: $(echo "$image" | clean) ($(($(wc -c <"$image") / 1048576)) MB), stamp: $([[ -f $image.stamp ]] && echo yes)"

echo "== 2. later runs start the image"
for _ in 1 2 3; do secs cl-repo --version 2>&1 | clean; done

echo "== 3. CL_REPO_IMAGE=0: load the client from fasls, as before"
for _ in 1 2; do CL_REPO_IMAGE=0 secs cl-repo --version 2>&1 | clean; done

echo "== 4. a real command in the image"
secs cl-repo info alexandria 2>&1 | head -4 | clean

echo "== 5. failure path: a failing command reports its error and exits non-zero"
secs cl-repo info no-such-system-535 2>&1 | tail -3 | clean

echo "== 6. failure path: a damaged image is probed, rebuilt once, then used"
printf 'not an image\n' >"$image"; chmod +x "$image"
secs cl-repo --version 2>&1 | clean
secs cl-repo --version 2>&1 | clean
