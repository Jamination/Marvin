# A compiler older than the library next to it (a checkout where std/ changed and build/marvin
# was not rebuilt): calling a function that only the library on disk declares says so, as a
# plain call and as a method call. Without such a checkout around the compiler, no hint.
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
mkdir -p co/build co/std co/src
cp "$MARVIN" co/build/marvin
cp "$REPO"/std/*.marv co/std/
printf '\n// newer than the compiler\nfn brand_new_thing(f: *File) -> bool {\n    return true\n}\n' >>co/std/asset.marv
cp "$REPO/src/prelude.marv" co/src/
printf '\nfn brand_new_core(x: i64) -> i64 {\n    return x\n}\n' >>co/src/prelude.marv
cat > t.marv <<'EOF2'
use std.asset

fn main() {
    f: File
    brand_new_thing(&f)
    f.brand_new_thing()
    brand_new_core(1)
}
EOF2
co/build/marvin check t.marv >out 2>&1 && fail "check passed"
grep -q "unknown function \`brand_new_thing\` (\`brand_new_thing\` is declared in .*co/std/asset.marv, but not in the library built into this compiler" out || fail "plain call: $(cat out)"
grep -q "no function \`brand_new_thing\` to call on File .*co/std/asset.marv, but not in the library built into this compiler" out || fail "method call: $(cat out)"
grep -q "unknown function \`brand_new_core\` (\`brand_new_core\` is declared in .*co/src/prelude.marv" out || fail "core: $(cat out)"
# the compiler alone: nothing on disk to compare with
mkdir -p alone
cp "$MARVIN" alone/marvin
alone/marvin check t.marv >out 2>&1 && fail "check passed"
grep -q "is declared in" out && fail "a hint without a checkout: $(cat out)"
exit 0
