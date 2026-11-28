# `when`, -D, `if` on constants and `marvin check --all-targets` on the command line: code and
# data of a branch that is not taken are not in the executable at any optimisation level
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
cat > dead.marv <<'EOF'
const DEBUG = false
when DEBUG {
    fn dump() { print("MARKER_WHEN_DECL") }
}
fn only_debug() { print("MARKER_ONLY_CALLED_FROM_DEAD_CODE") }
fn main() {
    if DEBUG {
        print("MARKER_IF_THEN")
        only_debug()
    }
    when DEBUG {
        print("MARKER_WHEN_STMT")
        dump()
    }
    if !DEBUG && TARGET_OS == Linux {
        print("live")
    } else {
        print("MARKER_IF_ELSE")
    }
    print("LIVE_STRING")
}
EOF
for mode in -O0 ""; do
  "$MARVIN" build $mode dead.marv -o dead || fail "build $mode"
  [[ $(./dead) == $'live\nLIVE_STRING' ]] || fail "output $mode"
  grep -q LIVE_STRING dead || fail "the live string is missing ($mode)"
  grep -q MARKER_ dead && fail "dead code or data left in the executable ($mode): $(grep -ao 'MARKER_[A-Z_]*' dead | sort -u | tr '\n' ' ')"
  grep -q only_debug dead && fail "a function called only from dead code is in the executable ($mode)"
  # with -D DEBUG the same code is there
  "$MARVIN" build $mode -D DEBUG dead.marv -o dead_d || fail "build -D DEBUG $mode"
  for m in MARKER_WHEN_DECL MARKER_IF_THEN MARKER_ONLY_CALLED_FROM_DEAD_CODE MARKER_WHEN_STMT; do
    grep -q $m dead_d || fail "-D DEBUG: $m missing ($mode)"
  done
done
# MARVIN_DISABLE=constif,deaddata: the dead branch stays (the comparison for the corpus)
MARVIN_DISABLE=constif,deaddata "$MARVIN" build -O0 dead.marv -o dead_k || fail "build with MARVIN_DISABLE"
grep -q MARKER_IF_THEN dead_k || fail "MARVIN_DISABLE=constif,deaddata removes the branch"
# --all-targets: every target checked; an error of one target names it
cat > plat.marv <<'EOF'
when TARGET_OS == Windows {
    fn sep() -> str { 1 }
} else {
    fn sep() -> str { "/" }
}
fn main() { print(sep()) }
EOF
"$MARVIN" check plat.marv 2>err || fail "plat.marv: Linux check"
"$MARVIN" check --all-targets plat.marv 2>err; [[ $? == 1 ]] || fail "--all-targets: status"
grep -q 'plat.marv:2:25: error: type mismatch: expected str, found i64 (--target windows)' err || fail "--all-targets: $(cat err)"
grep -q 'error(s)' err || fail "--all-targets: count"
"$MARVIN" check --all-targets --json plat.marv >out 2>err; grep -q '"line":2,"col":25,"message":"type mismatch.*(--target windows)"' out || fail "--all-targets --json: $(cat out)"
"$MARVIN" build --all-targets plat.marv 2>err; [[ $? == 2 ]] || fail "--all-targets with build: status"
"$MARVIN" check --all-targets --target linux plat.marv 2>err; [[ $? == 2 ]] || fail "--all-targets with --target: status"
printf 'fn main() {}\n' > ok.marv
"$MARVIN" check --all-targets ok.marv || fail "--all-targets of a correct program"
# -D on the command line
"$MARVIN" check -D 1x ok.marv 2>err; [[ $? == 2 ]] || fail "-D 1x: status"
grep -q -- '-D needs the name of a constant' err || fail "-D 1x: message"
"$MARVIN" check -D A=1 -D A=2 ok.marv 2>err; [[ $? == 2 ]] || fail "-D twice: status"
"$MARVIN" check -D ok.marv 2>err; [[ $? == 2 ]] || fail "-D followed by the file: the file is taken as the name"
printf 'const N = 1\nfn main() { print(N) }\n' > n.marv
[[ $("$MARVIN" run -DN=42 n.marv) == 42 ]] || fail "-DNAME=VALUE in one word"
# sigs: the declarations of the taken branches only
"$MARVIN" sigs plat.marv >out || fail "sigs"
[[ $(grep -c 'fn sep' out) == 1 ]] && grep -q 'plat.marv:4: fn sep() -> str' out || fail "sigs: $(cat out)"
exit 0
