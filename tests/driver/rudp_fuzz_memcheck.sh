# std.rudp against millions of hostile datagrams (tests/std/rudp_fuzz.marv with 2000000) and a
# long steady run (tests/std/rudp_steady.marv), both with MARVIN_CHECK_MEMORY=1: released memory
# is never reused and a container growing in the wrong arena stops the program, so a use of
# freed buffers or a stray allocation would show here
set -u
MARVIN=$1; D=$2
ROOT=$(cd "$(dirname "$MARVIN")/.." && pwd)
fail() { echo "FAIL: $*"; exit 1; }
"$MARVIN" build "$ROOT/tests/std/rudp_fuzz.marv" -o "$D/fuzz" >"$D/err" 2>&1 || fail "build fuzz: $(cat "$D/err")"
MARVIN_CHECK_MEMORY=1 "$D/fuzz" 2000000 >"$D/out" 2>"$D/err" || fail "fuzz: $(tail -5 "$D/err")"
cmp -s "$D/out" "$ROOT/tests/std/rudp_fuzz.out" || fail "fuzz output: $(diff "$D/out" "$ROOT/tests/std/rudp_fuzz.out")"
"$MARVIN" build "$ROOT/tests/std/rudp_steady.marv" -o "$D/steady" >"$D/err" 2>&1 || fail "build steady: $(cat "$D/err")"
MARVIN_CHECK_MEMORY=1 "$D/steady" >"$D/out" 2>"$D/err" || fail "steady: $(tail -5 "$D/err")"
cmp -s "$D/out" "$ROOT/tests/std/rudp_steady.out" || fail "steady output: $(diff "$D/out" "$ROOT/tests/std/rudp_steady.out")"
exit 0
