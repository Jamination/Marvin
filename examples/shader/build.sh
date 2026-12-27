#!/usr/bin/env bash
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
compiler=${MARVIN:-"$root/build/marvin"}
out=${1:-"$root/examples/shader"}
mkdir -p "$out"
stage() {
    src=$1 file=$2
    shift 2
    "$compiler" shader "$root/examples/shader/$src.marv" "$@" -o "$out/$file.spv" --reflect
    if command -v spirv-val >/dev/null; then spirv-val --target-env vulkan1.0 "$out/$file.spv"; fi
}
pair() {
    src=$1 file=$2
    shift 2
    "$compiler" shader "$root/examples/shader/$src.marv" "$@" -o "$out/$file" --reflect
    if command -v spirv-val >/dev/null; then
        for ext in vert frag; do spirv-val --target-env vulkan1.0 "$out/$file.$ext.spv"; done
    fi
}
pair material material --vertex vertex --fragment fragment --binding-base 1
stage material light.frag --fragment fragment --binding-base 1 --watch light
stage particles particles.comp --compute advance
stage bounds bounds.comp --compute probe --workgroup 32,1,1
stage exchange exchange.comp --compute exchange
stage shadows depth.vert --vertex light_vertex
pair shadows shadows --vertex vertex --fragment inspect
pair shadows filtered --vertex project --fragment shade_shadow --binding-base 1
stage process paint.comp --compute paint --workgroup 8,8,1
stage process invert.comp --compute invert --workgroup 8,8,1
pair mips mips --vertex vertex --fragment fragment
stage process atomic.comp --compute atomic_probe --workgroup 1,1,1
pair visibility geometry --vertex vertex --fragment fragment
stage visibility occluder.vert --vertex depth_vertex
stage visibility reduce.comp --compute reduce_depth --workgroup 8,8,1
stage visibility cull.comp --compute cull
stage visibility resolve.comp --compute resolve --workgroup 8,8,1
