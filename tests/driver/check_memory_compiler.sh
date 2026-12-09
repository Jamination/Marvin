# The compiler is a Marvin program, so MARVIN_CHECK_MEMORY=1 in the environment checks the
# compiler too (memory released by reset() / release() is taken away, so a later use faults).
# It must stay clean: build (optimised, -O0, for Windows), test, check, and compiling the
# compiler itself, with the same executables as without the variable. (It once used the
# memory of a function's work region after resetting it: opt/mod.marv keep_func.)
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
cat > t.marv <<'EOF2'
fn twice(x: i64) -> i64 {
    return 2 * x
}

fn main() -> i64 {
    v := vec[i64]()
    for i in 0..100 {
        v.push(twice(i))
    }
    print(v.len, v[99])
    0
}

test "twice" {
    assert twice(4) == 8
}
EOF2
for o in "" "-O0" "--target windows"; do
  # shellcheck disable=SC2086
  "$MARVIN" build $o t.marv -o plain >/dev/null 2>err || fail "build $o: $(cat err)"
  # shellcheck disable=SC2086
  MARVIN_CHECK_MEMORY=1 "$MARVIN" build $o t.marv -o checked >/dev/null 2>err || fail "checked build $o: $(head -5 err)"
  cmp -s plain checked || fail "build $o: another executable under MARVIN_CHECK_MEMORY"
  if [[ $o != "--target windows" ]]; then
    [[ $(MARVIN_CHECK_MEMORY=1 ./checked) == "100 198" ]] || fail "run $o"
  fi
done
MARVIN_CHECK_MEMORY=1 "$MARVIN" test t.marv -o tt >out 2>err || fail "test: $(head -5 err)"
grep -q "ok   twice" out || fail "test: $(cat out)"
MARVIN_CHECK_MEMORY=1 "$MARVIN" check -W t.marv >out 2>err || fail "check: $(head -5 err)"
# the compiler itself (every pass of the optimiser and the back end, in its worker threads)
"$MARVIN" build "$REPO/src/main.marv" -o m1 >/dev/null 2>err || fail "compiler: $(cat err)"
MARVIN_CHECK_MEMORY=1 "$MARVIN" build "$REPO/src/main.marv" -o m2 >/dev/null 2>err || fail "compiler under MARVIN_CHECK_MEMORY: $(head -5 err)"
cmp -s m1 m2 || fail "the compiler built under MARVIN_CHECK_MEMORY differs"
exit 0
