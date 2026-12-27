#!/usr/bin/env bash
# cl-repo hosted by Miser (cl-repository#630). Usage: demo.sh MISER
# MISER: absolute path of a miser executable. CL_REPO: the client's launcher
# (default: cl-repo on PATH). Needs Roswell with an SBCL. Stores, caches and
# settings go to a temporary root; the client's own tree is only read.
set -uo pipefail

miser="${1:?usage: demo.sh /path/to/miser}"
repo="${CL_REPO:-cl-repo}"
root="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$root"' EXIT

clean() { sed -e "s|$root|<tmp>|g" -e "s|$miser|<miser>|g" -e "s|$HOME|~|g"; }
on() { # on HOST args...: cl-repo under that host, in a store of its own
  local host="$1"; shift
  [[ $host == miser ]] && export CL_REPO_HOST_LISP="$miser" || export CL_REPO_HOST_LISP="$host"
  XDG_DATA_HOME="$root/${host//\//_}/data" XDG_CACHE_HOME="$root/${host//\//_}/cache" \
    CL_REPO_IMAGE_DIR="$root/${host//\//_}/image" "$repo" "$@"
}
secs() {
  local t0 t1 rc; t0=$(perl -MTime::HiRes=time -e 'printf "%.2f", time')
  "$@"; rc=$?
  t1=$(perl -MTime::HiRes=time -e 'printf "%.2f", time')
  echo "  exit $rc, $(perl -e "printf '%.2f', $t1 - $t0") s"
}
project() { # project DIR: a project with one dependency and one test
  mkdir -p "$1" && cd "$1" || exit 1
  cat >demo-host.asd <<'LISP'
(defsystem "demo-host"
  :version "0.1.0"
  :depends-on ("alexandria")
  :components ((:file "demo-host"))
  :in-order-to ((test-op (test-op "demo-host/tests"))))
(defsystem "demo-host/tests"
  :depends-on ("demo-host" "rove")
  :components ((:file "tests"))
  :perform (test-op (o c) (symbol-call :rove :run c)))
LISP
  echo '(defpackage #:demo-host (:use #:cl) (:export #:total)) (in-package #:demo-host) (defun total (x) (reduce (function +) (alexandria:flatten x)))' >demo-host.lisp
  echo '(defpackage #:demo-host/tests (:use #:cl #:rove)) (in-package #:demo-host/tests) (deftest total (ok (= 6 (demo-host:total (quote (1 (2 (3)))))))  (ok (search "SBCL" (lisp-implementation-type)) "the test image is SBCL"))' >tests.lisp
}

for host in miser roswell; do
  echo "== $host: first run saves the client's image, later runs start it"
  on $host --version >/dev/null 2>&1
  secs on $host --version 2>&1 | clean
  echo "== $host: sync a project, then test it"
  project "$root/$host/project"
  secs on $host sync 2>&1 | tail -2 | clean
  on $host test 2>&1 | grep -E '^TOTAL|test image' | sed 's/ log: .*//' | clean
done

echo "== the lock files of both hosts"
cmp "$root/miser/project/cl-repo.lock" "$root/roswell/project/cl-repo.lock" && echo "  identical, $(wc -c <"$root/miser/project/cl-repo.lock" | tr -d ' ') bytes"

echo "== failure path: no such executable: a note, then Roswell's Lisp"
secs on /no/such/miser --version 2>&1 | clean

echo "== failure path: a package that does not exist"
secs on miser info no-such-system-630 2>&1 | tail -2 | clean
