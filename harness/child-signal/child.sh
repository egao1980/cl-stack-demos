#!/bin/sh
# Child program owned by the harness/child-signal demo. It installs traps with
# the shell and prints markers to stdout; the demo drives it through
# process-protocol only (launch, kill :signal, wait).
mode=${1:-int}

case "$mode" in
  int)
    trap 'echo "child caught INT"; exit 40' INT
    trap 'echo "child caught TERM"; exit 41' TERM
    echo ready
    while :; do sleep 0.05; done
    ;;
  term)
    trap 'echo "child caught TERM"; exit 41' TERM
    echo ready
    while :; do sleep 0.05; done
    ;;
  group)
    trap 'echo "parent caught TERM"; exit 42' TERM
    flag="${TMPDIR:-/tmp}/child-signal-ready.$$"
    /bin/sh "$0" group-child "$flag" &
    while [ ! -f "$flag" ]; do sleep 0.01; done
    rm -f "$flag"
    echo ready
    wait
    ;;
  group-child)
    trap 'echo "grandchild caught TERM"; exit 43' TERM
    : > "$2"
    while :; do sleep 0.05; done
    ;;
  *)
    echo "unknown mode: $mode" >&2
    exit 64
    ;;
esac
