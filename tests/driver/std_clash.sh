# declarations of bundled modules (read from MARVIN_STD_DIR): two modules declaring the same name
# is an error, as is a module redeclaring a core library function with the same parameter
# types; a module may declare a value with the name of a core type
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
mkdir std
printf 'struct Clash { a: i64 }\n' > std/image.marv
printf 'struct Clash { b: i64 }\n' > std/asset.marv
printf 'use std.image\nuse std.asset\nfn main() {}\n' > a.marv
MARVIN_STD_DIR=std "$MARVIN" check a.marv 2>err; [[ $? == 1 ]] || fail "two modules: status"
grep -qF '<std/asset.marv>:1:1: error: `Clash` is already declared at <std/image.marv>:1:1' err || fail "two modules: $(cat err)"
printf 'fn pow(x: f64, y: f64) -> f64 { x }\n' > std/image.marv
MARVIN_STD_DIR=std "$MARVIN" check a.marv 2>err; [[ $? == 1 ]] || fail "core function: status"
grep -qF '<std/image.marv>:1:1: error: `pow` is already declared with these parameter types at <std/math.marv>' err || fail "core function: $(cat err)"
# (as std.dx12's methods named `Map` next to the core's `Map[K, V]`)
printf 'fn Vec(x: i64) -> i64 { x * 2 }\nfn twice(v: Vec[i64]) -> i64 { Vec(v.len) }\n' > std/image.marv
printf 'use std.image\nfn main() {\n v := vec_of([]i64{1, 2, 3})\n print(twice(v), Vec(5))\n}\n' > b.marv
MARVIN_STD_DIR=std "$MARVIN" run b.marv >out 2>err || fail "module value with a core type name: $(cat err)"
[[ $(cat out) == "6 10" ]] || fail "module value with a core type name: output $(cat out)"
exit 0
