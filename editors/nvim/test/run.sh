#!/bin/bash
# Tests of editors/nvim: the syntax groups, the indentation (it leaves the sources that
# marvin fmt laid out, src/ and std/, as they are), `marvin lsp` through Neovim's LSP client,
# :MarvinFmt and :MarvinCheck; movement by declaration, the text objects, % and go to
# definition with and without the server. Needs Neovim 0.11 or newer.
# Usage: editors/nvim/test/run.sh [path/to/marvin]   (default: build/marvin)
set -u
cd "$(dirname "$0")/../../.." || exit 2
marvin=$(realpath "${1:-build/marvin}")
tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT
if ! nvim --headless -u NONE -i NONE -n -l editors/nvim/test/run.lua "$PWD" "$marvin" "$tmp"; then
  echo "nvim: FAIL"; exit 1
fi
echo "nvim: ok"
