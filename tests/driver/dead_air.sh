# Compiler regressions from the Dead Air renderer.
set -eu
compiler=$(realpath "$1")
root=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$2"
cd "$2"
cat > shadow.marv <<'MARV'
gate: str
level: i64
fn draw(value: i64) {
    col := 0
    if true {
        col := 42
        col += 1
        value := 3
        print(value)
        level := 5
        print(level)
        gate := 2.0
        print(gate)
    }
    if true {
        col := col + 1
        print(col)
    }
    print(col)
    print(value)
}
fn main() { draw(0) }
MARV
"$compiler" check -W --json shadow.marv >warnings
python3 - <<'PY'
import json
rows = json.load(open("warnings"))
assert sorted(d["line"] for d in rows) == [6,8,10], rows
assert all(d["code"] == "W0007" and "`=`" in d["fix"] for d in rows)
PY
"$compiler" check --json shadow.marv | grep -qx '\[\]'
if "$compiler" check -W --deny-warnings shadow.marv 2>err; then exit 1; fi
sed 's/if true {/if true || false \&\& true {/' shadow.marv >mixed.marv
"$compiler" check -W --json mixed.marv >warnings
python3 -c 'import json; assert {d["code"] for d in json.load(open("warnings"))} == {"W0006", "W0007"}'

cat > recurse.marv <<'MARV'
fn count(n: i64) -> i64 {
    if n == 0 { return 0 }
    1 + count(n - 1)
}
fn main() -> i64 {
    print(args()[1])
    print(count(4))
    return 7
}
MARV
status=0
"$compiler" profile recurse.marv --filter count -- hello >out 2>stats || status=$?
test "$status" = 7 || { cat stats; exit 1; }
printf 'hello\n4\n' | diff - out
grep -Eq ' +5 +count +.*recurse.marv:1' stats
if grep -q ' main ' stats; then exit 1; fi
test -x recurse.profile

cat > threads.marv <<'MARV'
use std.os
fn leaf(n: i64) -> i64 { n + 1 }
fn work(n: i64) {
    sum := 0
    for i in 0..n { sum += leaf(i) }
    assert(sum > 0)
}
fn main() {
    t, ok := thread_spawn(work, 10000)
    assert(ok)
    work(10000)
    thread_join(&t)
    region_free(&t.region)
}
MARV
"$compiler" profile threads.marv >out 2>stats
grep -Eq ' +20000 +leaf +.*threads.marv:2' stats
grep -Eq ' +2 +work +.*threads.marv:3' stats

cp "$root/examples/shader/gradient.marv" .
for stage in vertex fragment; do
    "$compiler" shader gradient.marv --"$stage" "$stage" -o "$stage.spv"
    test "$(od -An -N4 -tx4 "$stage.spv" | tr -d ' ')" = 07230203
    if command -v spirv-val >/dev/null; then
        spirv-val --target-env vulkan1.0 "$stage.spv"
    fi
done
if "$compiler" shader gradient.marv --vertex vertex -o ./gradient.marv 2>err; then exit 1; fi
cmp gradient.marv "$root/examples/shader/gradient.marv"
echo 'fn bad(v: vec4) -> vec4 { print(v.x); return v }' >bad.marv
if "$compiler" shader bad.marv --fragment bad -o bad.spv --json >err; then exit 1; fi
python3 -c 'import json; assert json.load(open("err"))[0]["code"] == "E0903"'
test ! -e bad.spv

# The checked-in GPU demo modules must come from the matching Marvin source.
for stage in vertex fragment; do
    "$compiler" shader "$root/examples/gpu/mesh.marv" --"$stage" "$stage" -o "gpu-$stage.spv"
    cmp "gpu-$stage.spv" "$root/examples/gpu/$stage.spv"
    if command -v spirv-val >/dev/null; then
        spirv-val --target-env vulkan1.0 "gpu-$stage.spv"
    fi
done
