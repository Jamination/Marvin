#!/usr/bin/env bash
# Publish only after both programs and their host interfaces compile.
set -eu
cd "$(dirname "$0")"
m=${MARVIN:-../../build/marvin}
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
"$m" shader sky.marv --vertex vertex --fragment fragment --bindings Ridge -o "$out/ridge" > "$out/ridge.marv"
"$m" shader sky.marv --compute lake --workgroup 8,8,1 --bindings Lake -o "$out/lake.comp.spv" > "$out/lake.marv"
"$m" fmt "$out/ridge.marv" "$out/lake.marv"
cp main.marv "$out"
"$m" check "$out/main.marv"
cp "$out"/{ridge.marv,lake.marv,ridge.vert.spv,ridge.frag.spv,lake.comp.spv} .
