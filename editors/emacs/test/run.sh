#!/bin/bash
# Tests of editors/emacs/marvin-mode.el: it byte-compiles without a warning, its indentation leaves
# the sources that marvin fmt laid out (src/, std/) as they are, and Eglot talks to `marvin lsp`
# (sweep.el); the syntax table, movement by declaration and by expression, and M-. (nav.el).
# Usage: editors/emacs/test/run.sh [path/to/marvin]   (default: build/marvin)
set -u
cd "$(dirname "$0")/../../.." || exit 2
root=$PWD
marvin=$(realpath "${1:-build/marvin}")
tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT
cp editors/emacs/marvin-mode.el "$tmp/"
if ! emacs -Q --batch --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile "$tmp/marvin-mode.el"; then
  echo "emacs: FAIL: marvin-mode.el does not byte-compile cleanly"; exit 1
fi
mkdir "$tmp/work"
if ! emacs -Q --batch -L editors/emacs -l editors/emacs/test/sweep.el -- "$root" "$marvin" "$tmp/work"; then
  echo "emacs: FAIL"; exit 1
fi
mkdir "$tmp/nav"
if ! emacs -Q --batch -L editors/emacs -l editors/emacs/test/nav.el -- "$root" "$marvin" "$tmp/nav"; then
  echo "emacs: FAIL (nav.el)"; exit 1
fi
echo "emacs: ok"
