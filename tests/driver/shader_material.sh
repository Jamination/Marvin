#!/usr/bin/env bash
set -eu
compiler=$(realpath "$1")
root=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$2"
cd "$2"
cp "$root"/examples/afterglow/{sky.marv,build.sh,main.marv} .
MARVIN="$compiler" bash build.sh
for f in ridge.marv lake.marv ridge.vert.spv ridge.frag.spv lake.comp.spv; do
    cmp "$f" "$root/examples/afterglow/$f"
done
if command -v spirv-val >/dev/null; then
    for f in *.spv; do spirv-val --target-env vulkan1.0 "$f"; done
fi
"$compiler" check --all-targets -W --deny-warnings main.marv
pair() { "$compiler" shader "$root/examples/shader/material.marv" --vertex vertex --fragment fragment "$@"; }
pair --binding-base 1 --bindings Fabric > fabric.marv
"$compiler" check --all-targets fabric.marv
grep -q 'bind_albedo: \*GpuImage' fabric.marv
if pair --binding-base 2 --bindings Gap >bad 2>err; then exit 1; fi
grep -q 'dense slots' err
if pair --bindings 'no-name' >bad 2>err; then exit 1; fi
if pair --bindings Both --reflect >bad 2>err; then exit 1; fi

cat >shared.marv <<'MARV'
use std.shader
fn vertex(p: vec4, tint: ShaderUniform[vec4]) -> (vec4, vec4) { return (p, tint.value) }
fn fragment(c: vec4, tint: ShaderUniform[vec4]) -> vec4 { return c * tint.value }
MARV
"$compiler" shader shared.marv --vertex vertex --fragment fragment --bindings Shared >shared_host.marv
"$compiler" check shared_host.marv
test "$(grep -c ': .GpuBuffer$' shared_host.marv)" = 1
"$compiler" shader shared.marv --vertex vertex --fragment fragment --bindings Split --binding-base 1 >split.marv
"$compiler" check split.marv
grep -q 'fragment_tint: .GpuBuffer' split.marv
"$compiler" shader "$root/examples/shader/mips.marv" --vertex vertex --fragment fragment --bindings Mips >mips.marv
"$compiler" check mips.marv
grep -q GPU_MIP_SAMPLER mips.marv

# Exercise the actual compiler subprocess and replacement pipelines where available.
if ! bash "$root/tests/sys/shader_driven.need"; then exit 0; fi
"$compiler" build "$root/tests/driver/material_live.marv" -o live
VK_LAYER_VALIDATE_SYNC=1 ./live "$compiler" || test $? = 77
