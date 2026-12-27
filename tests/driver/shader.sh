#!/usr/bin/env bash
# Native shader ABI, binary reproducibility, validator and failure paths.
set -eu
compiler=$(realpath "$1")
root=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$2"
cd "$2"
MARVIN="$compiler" "$root/examples/shader/build.sh" "$PWD" >interfaces
for spv in material.vert material.frag light.frag particles.comp bounds.comp exchange.comp depth.vert shadows.vert shadows.frag filtered.vert filtered.frag paint.comp invert.comp atomic.comp mips.vert mips.frag geometry.vert geometry.frag occluder.vert reduce.comp cull.comp resolve.comp; do
    cmp "$spv.spv" "$root/examples/shader/$spv.spv"
done
python3 - <<'PY'
import json
pair, watch, p, b, exchange, depth, shadows, filtered, paint, invert, mips, atomic, geometry, occluder, reduce, cull, resolve = map(json.loads,open("interfaces"))
assert geometry['fragment']['outputs'] == ['vec4','vec4']
assert geometry['vertex']['inputs'] == ['vec4','vec4']
assert [b['format'] for b in resolve['bindings']] == ['rgba32f','rgba8','rgba8']
assert reduce['workgroup']==[8,8,1] and cull['workgroup']==[64,1,1]
assert paint["workgroup"] == [8,8,1] and paint["shared_bytes"] == 256
assert paint["bindings"][0]["kind"] == "storage_image"
assert all(r["format"] == "rgba8" for r in invert["bindings"])
assert mips["fragment"]["bindings"][0]["type"] == "ShaderMipTexture"
assert atomic["workgroup"] == [1,1,1]
assert [r["binding"] for r in filtered["fragment"]["bindings"]]==[1,2]
assert exchange['shared_bytes']==256 and p['shared_bytes']==0
assert depth['outputs']==[] and depth['push_constant_bytes']==64
assert shadows['fragment']['bindings'][0]['type']=='ShaderShadow'
v, f = pair["vertex"], pair["fragment"]
assert watch.pop("watch") == "light" and watch == f
assert v['inputs'] == ['vec4','vec4'] and v['outputs'] == f['inputs'] == ['vec2']
assert f['outputs'] == ['vec4'] and f['stage'] == 'fragment'
assert [(x['set'],x['binding'],x['kind']) for x in v['bindings']+f['bindings']] == [
    (0,0,'uniform_buffer'), (0,1,'combined_image_sampler'), (0,2,'uniform_buffer')]
assert p['workgroup'] == [64,1,1] and b['workgroup'] == [32,1,1]
assert all(x['type'] == '[]vec4' for x in p['bindings'])
assert b['inputs'] == b['outputs'] == [] and b['stage'] == 'compute'
PY
echo preserve >original
cp original out.spv
reject() {
    echo "$1" >bad.marv
    if "$compiler" shader bad.marv "--$2" bad -o out.spv --json >err; then exit 1; fi
    python3 -c 'import json; d=json.load(open("err"))[0]; assert d["code"]=="E0903",d'
    cmp original out.spv
}
reject 'fn bad(v: []vec3) {}' compute
reject 'fn bad(v: f32) {}' compute
reject 'fn bad(v: vec4) -> vec4 { return bad(v) }' fragment
reject 'fn bad(v: []vec4) -> vec4 { v[0] = vec4(1.0); return v[0] }' fragment
reject 'fn bad(v: vec2) -> vec2 { return v }' vertex
reject 'fn bad() -> vec4 { return vec4(0.0) }' compute
reject 'fn bad(v: vec4) -> vec4 { print(v.x); return v }' fragment
for args in '--workgroup 4,1' '--workgroup 0,2,3' '--workgroup 64,64,1' '--workgroup 1,1,65' '--binding-base -1' '--reflect --json' '--vertex bad'; do
    if "$compiler" shader "$root/examples/shader/particles.marv" --compute advance $args -o out.spv >err 2>&1; then exit 1; fi
    cmp original out.spv
done
cat >nested.marv <<'MARV'
fn inner(v: f32) -> f32 { return sqrt(abs(v)) }
fn outer(v: f32) -> f32 { return inner(v) + inner(v * v) }
fn branch(v: vec4) -> vec4 {
    if v.x > 0.0 { return -v }
    c := v
    for i in 0..2 {
        loop {
            if c.x > 0.0 { break }
            c.x = outer(c.y)
            break
        }
    }
    if c.y < 0.0 { return normalize(c) } else { return c }
}
MARV
"$compiler" shader nested.marv --fragment branch -o nested.spv
if command -v spirv-val >/dev/null; then spirv-val --target-env vulkan1.0 nested.spv; fi

# Pair validation works without writing modules and in either argument order.
material="$root/examples/shader/material.marv"
"$compiler" shader "$material" --fragment fragment --vertex vertex --binding-base 1 --json >result
python3 -c 'import json; assert json.load(open("result")) == []'
"$compiler" shader "$material" --fragment fragment --vertex vertex --binding-base 1 --watch light -o watched
cmp watched.vert.spv material.vert.spv
cmp watched.frag.spv light.frag.spv
cp original sentinel.vert.spv
cp original sentinel.frag.spv
badpair() {
    expected=$1
    shift
    if "$compiler" shader "$@" --vertex vertex --fragment fragment -o sentinel --json >err; then exit 1; fi
    python3 - "$expected" <<'PY'
import json,sys
d, = json.load(open('err'))
assert d['code']=='E0903' and sys.argv[1] in d['message'],d
assert d['line'] > 0 and d['col'] > 0
PY
    cmp sentinel.vert.spv original
    cmp sentinel.frag.spv original
}
badpair 'set 0 binding 0' "$material"
python3 -c 'import json; assert json.load(open("err"))[0]["fix"].startswith("use --binding-base 1")'
badpair 'no variable' "$material" --watch misspelled --binding-base 1
badpair 'fragment input or local' "$material" --watch tint --binding-base 1
cat >pair.marv <<'MARV'
fn vertex(p: vec4) -> (vec4, vec2) { return (p, p.xy) }
fn fragment(v: vec3) -> vec4 { return vec4(v, 1.0) }
MARV
badpair 'location 0 expects vec3' pair.marv
sed 's/v: vec3/v: vec2, u: f32/;s/vec4(v, 1.0)/vec4(v, u, 1.0)/' pair.marv >missing.marv
badpair 'location 1 needs f32' missing.marv
head -1 pair.marv >extra.marv
echo 'fn fragment() -> vec4 { return vec4(1.0) }' >>extra.marv
badpair 'location 0 has no matching input' extra.marv
cat >shared.marv <<'MARV'
use std.shader
fn vertex(p: vec4, a: ShaderUniform[vec4]) -> vec4 { return p * a.value }
fn fragment(b: ShaderUniform[vec4]) -> vec4 { return b.value }
MARV
"$compiler" shader shared.marv --vertex vertex --fragment fragment -o shared
sed 's/a: ShaderUniform\[vec4\]/a: ShaderUniform[mat4]/;s/p \* a.value/a.value * p/' shared.marv >layout.marv
badpair 'ShaderUniform[mat4]' layout.marv
cat >helper.marv <<'MARV'
fn nested(v: vec4) -> vec4 { print(v); return v }
fn fragment(v: vec4) -> vec4 { return nested(v) }
MARV
if "$compiler" shader helper.marv --fragment fragment -o out.spv --json >err; then exit 1; fi
python3 -c 'import json; d,=json.load(open("err")); assert "fragment -> nested" in d["message"] and d["line"] == 1,d'
cmp original out.spv

# Inspect actual SPIR-V records even on machines without SPIRV-Tools.
"$compiler" shader "$material" --vertex vertex --fragment fragment --binding-base 1 -g -o debug
"$compiler" shader "$root/examples/shader/particles.marv" --compute advance -g -o debug.comp.spv
python3 - "$material" <<'PY'
import pathlib,struct,sys
def records(path):
    data = pathlib.Path(path).read_bytes()
    words = struct.unpack('<%dI'%(len(data)//4),data)
    pos = 5
    while pos < len(words):
        size,code = divmod(words[pos],65536)
        assert size and pos+size <= len(words)
        yield code,words[pos+1:pos+size]
        pos += size
def string(words):
    return struct.pack('<%dI'%len(words),*words).split(b'\0')[0]
ops = list(records('debug.frag.spv'))
file, = [args for op,args in ops if op==7]
assert string(file[1:]).decode()==sys.argv[1]
src, = [args for op,args in ops if op==3]
assert src[2]==file[0] and string(src[3:])==pathlib.Path(sys.argv[1]).read_bytes()
names={string(a[1:]) for op,a in ops if op==5}
assert {b'fragment',b'shade',b'light',b'texel',b'albedo'} <= names
lines = [a for op,a in ops if op==8]
assert lines and all(a[0]==file[0] and a[1]>0 and a[2]>0 for a in lines)
assert any(b'light :=' in string(src[3:]).splitlines()[a[1]-1] for a in lines)
assert not any(op in (2,3,5,7,8) for op,a in records('material.frag.spv'))
PY
for stage in vert frag comp; do
    release=material.$stage.spv
    if test "$stage" = comp; then release=particles.comp.spv; fi
    if command -v spirv-val >/dev/null; then spirv-val --target-env vulkan1.0 debug.$stage.spv; fi
    if command -v spirv-opt >/dev/null; then
        spirv-opt --strip-debug --compact-ids debug.$stage.spv -o stripped.spv
        spirv-opt --compact-ids "$release" -o plain.spv
        cmp stripped.spv plain.spv
    fi
done

# Derivatives and workgroup collectives must execute uniformly, including
# through helpers that have already been compiled at a uniform call site.
reject 'use std.shader
fn bad(p: vec4) -> vec4 { return ddx(p) }' vertex
reject 'use std.shader
fn bad(p: vec4) -> vec4 { if p.x > 0.0 { return ddy(p) }; return p }' fragment
reject 'use std.shader
fn bad(p: vec4) -> vec4 { if p.x > 0.0 { return p }; return fwidth(p) }' fragment
reject 'use std.shader
fn edge(p: vec4) -> vec4 { return ddx(p) }
fn bad(p: vec4) -> vec4 { a := edge(p); return if p.x > 0.0 { edge(a) } else { p } }' fragment
reject 'use std.shader
fn bad(p: vec4) -> vec4 { if p.x > 0.0 && ddy(p.y) > 0.0 { return p }; return -p }' fragment
reject 'use std.shader
fn bad() -> vec4 { workgroup_barrier(); return vec4(0.0) }' fragment
reject 'use std.shader
fn bad() { if local_index() == 0 { workgroup_barrier() } }' compute
reject 'use std.shader
fn bad() { if local_index() == 0 { return }; workgroup_barrier() }' compute
reject 'use std.shader
fn bad() { for i in 0..3 { workgroup_barrier() } }' compute
reject 'use std.shader
fn bad() -> vec4 { tile := shared_vec4(); return tile[0] }' fragment
cat >over.marv <<'MARV'
use std.shader
fn over() { a := shared_vec4(); b := shared_f32(); a[0] = vec4(b[0]) }
MARV
if "$compiler" shader over.marv --compute over --workgroup 32,32,1 -o out.spv --json >err; then exit 1; fi
python3 -c 'import json; d,=json.load(open("err")); assert d["code"]=="E0903" and "16 KiB" in d["message"],d'
cmp original out.spv

cat >textures.marv <<'MARV'
use std.shader
fn vertex(p: vec4, tex: ShaderTexture) -> vec4 { return p * sample_2d(tex,p.xy) }
fn fragment(tex: ShaderShadow) -> vec4 { return vec4(sample_shadow(tex,vec2(0.5),0.5)) }
MARV
badpair 'ShaderShadow' textures.marv
cat >groups.marv <<'MARV'
use std.shader
fn exchange(output: []vec4) {
    a := shared_vec4()
    b := shared_vec4()
    c := shared_vec2()
    d := shared_f32()
    lane := local_index()
    a[lane] = vec4(1.0)
    b[lane] = vec4(2.0)
    c[lane] = vec2(3.0)
    d[lane] = 4.0
    workgroup_barrier()
    output[lane] = a[lane] + b[lane] + vec4(c[lane],d[lane],1.0)
}
MARV
"$compiler" shader groups.marv --compute exchange --workgroup 4,2,2 -g --reflect -o groups.spv >groups.json
python3 -c 'import json; d=json.load(open("groups.json")); assert d["shared_bytes"]==16*44 and len(d["bindings"])==1,d'
if command -v spirv-val >/dev/null; then spirv-val --target-env vulkan1.0 groups.spv; fi

# Wrong stage, element type, address or divergent implicit gradients.
reject 'fn bad(p: vec4, data: []u32) -> vec4 { atomic_add(&data[0],1); return p }' fragment
reject 'fn bad(data: []i32) { atomic_add(&data[0],1) }' compute
reject 'fn bad() { local: u32; atomic_store(&local,1) }' compute
reject 'use std.shader
fn bad(img: ShaderStorageImage) -> vec4 { return image_read(img,0,0) }' fragment
reject 'use std.shader
fn bad(t: ShaderMipTexture, data: []vec4) { data[0] = sample_auto(t,vec2(0.0)) }' compute
reject 'use std.shader
fn bad(v: vec2, t: ShaderMipTexture) -> vec4 { if v.x > 0.0 { return sample_auto(t,v) }; return vec4(1.0) }' fragment
cat >explicit.marv <<'MARV'
use std.shader
fn resize(id: ShaderInvocation, t: ShaderMipTexture, dst: ShaderStorageImage) {
    uv := vec2(f32(id.x),f32(id.y)) / 32.0
    image_write(dst,id.x,id.y,sample_lod(t,uv,2.0))
}
MARV
"$compiler" shader explicit.marv --compute resize -g -o explicit.spv
if command -v spirv-val >/dev/null; then spirv-val --target-env vulkan1.0 explicit.spv; fi

reject 'use std.shader
fn bad(v: vec4) -> vec4 { return v + f32(instance_index()) }' fragment
reject 'use std.shader
fn bad(data: []u32) { data[0] = vertex_index() }' compute
reject 'fn bad(c: vec4) -> (vec4,vec2) { return (c,c.xy) }' fragment
reject 'fn bad(c: vec4) -> (vec4,vec4,vec4,vec4,vec4) { return (c,c,c,c,c) }' fragment
cat >multi.marv <<'MARV'
use std.shader
fn vertex(p: vec4) -> (vec4,vec4) {
    i := vertex_index() + instance_index()
    return (p,vec4(f32(i)))
}
fn fragment(v: vec4) -> (vec4,vec4,vec4,vec4) {
    if v.x < 1.0 { return (v,v,v,v) }
    return (v,v*2.0,v*3.0,v*4.0)
}
MARV
"$compiler" shader multi.marv --vertex vertex --fragment fragment --watch v -g --reflect -o multi >multi.json
python3 -c 'import json; d=json.load(open("multi.json")); assert d["fragment"]["outputs"]==["vec4"]*4'
if command -v spirv-val >/dev/null; then
    for s in vert frag; do spirv-val --target-env vulkan1.0 multi.$s.spv; done
fi
