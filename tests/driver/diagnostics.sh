# no "missing fn main" when main was only lost to a syntax error; --json keeps the diagnostics
# on stdout
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
printf 'fn main() { x := `abc\n' > a.marv
"$MARVIN" build a.marv 2>err; [[ $? == 1 ]] || fail "status"
grep -q "unterminated raw string" err || fail "raw string error"
grep -q 'missing `fn main' err && fail "missing main reported after a syntax error"
printf 'fn f() {}\n' > b.marv
"$MARVIN" build b.marv 2>err; grep -q "missing \`fn main" err || fail "missing main not reported"
"$MARVIN" run b.marv 2>err; grep -q "missing \`fn main" err || fail "missing main not reported by run"
"$MARVIN" build b.marv --json >out 2>err; grep -q '"line":1,"col":1,"message":"missing' out || fail "json"
# `marvin check` (also --all-targets) and `marvin test` need no main: a file of a program checks alone
"$MARVIN" check b.marv 2>err || fail "check without main"
"$MARVIN" check --all-targets b.marv 2>err || fail "check --all-targets without main"
# every driver error is JSON with --json: unreadable input, command line, output path
"$MARVIN" check nosuch.marv --json >out 2>err; [[ $? == 1 ]] || fail "json missing: status"
grep -q '^\[{"file":"nosuch.marv","line":0,"col":0,"message":"cannot read' out || fail "json missing file"
[[ -s err ]] && fail "json missing file: stderr"
"$MARVIN" frob x.marv --json >out 2>err; [[ $? == 2 ]] || fail "json usage: status"
grep -q '"message":"unknown command frob"' out || fail "json usage"
printf 'fn main() {}\n' > m.marv
"$MARVIN" build m.marv --json -o /nonexistent/x >out 2>err; [[ $? == 1 ]] || fail "json write: status"
grep -q '"message":"cannot write' out || fail "json write"
"$MARVIN" build m.marv -o --json >out 2>err || fail "-o --json is a path"
[[ -x ./--json ]] || fail "-o --json output"
exit 0
