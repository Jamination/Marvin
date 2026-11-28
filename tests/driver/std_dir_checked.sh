# a bundled module read from MARVIN_STD_DIR (one being written) is type-checked in full by
# `marvin build` / `marvin run` as by `marvin check`, also in functions the program never reaches; the
# built-in modules are compiled only as far as the program reaches into them
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
mkdir std
printf 'fn unused_helper() -> i64 { y: i32 = 1; return wide(y) }\nfn wide(x: i64) -> i64 { x }\n' > std/net.marv
printf 'use std.net\nfn main() { print(1) }\n' > a.marv
for cmd in check build run; do
    MARVIN_STD_DIR=std "$MARVIN" $cmd a.marv >out 2>err; [[ $? == 1 ]] || fail "$cmd: status"
    grep -qF '<std/net.marv>:1:53: error: argument `x` of `wide`: expected i64, found i32' err || fail "$cmd: $(cat err)"
done
"$MARVIN" run a.marv >out 2>err || fail "built-in std.net: $(cat err)"
[[ $(cat out) == "1" ]] || fail "built-in std.net: output $(cat out)"
exit 0
