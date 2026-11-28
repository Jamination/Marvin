# `marvin fmt --json`: one JSON array on standard output for all files (syntax errors, unreadable
# files, and with --check the first line that would change); nothing when all is well
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $1"; exit 1; }
printf 'fn main() {\n    print(1)\n}\n' > good.marv
printf 'fn main() {\n  print(1)\n}\n' > bad.marv
printf 'fn main() {\n    print(1\n}\n' > err.marv
"$MARVIN" fmt --check --json good.marv >out 2>err; [[ $? == 0 ]] || fail "good: status"
[[ -s out || -s err ]] && fail "good: output $(cat out err)"
"$MARVIN" fmt --check --json good.marv bad.marv err.marv nosuch.marv >out 2>err; [[ $? == 1 ]] || fail "check: status"
[[ -s err ]] && fail "check: stderr $(cat err)"
grep -q '^\[{"file":"bad.marv","line":2,"col":1,"message":"not in the canonical layout' out || fail "check: bad.marv: $(cat out)"
grep -q '{"file":"err.marv","line":3,"col":1,"message":"expected' out || fail "check: err.marv: $(cat out)"
grep -q '{"file":"nosuch.marv","line":0,"col":0,"message":"cannot read' out || fail "check: nosuch.marv: $(cat out)"
[[ $(wc -l <out) == 1 ]] || fail "check: one line: $(cat out)"
cmp -s bad.marv <(printf 'fn main() {\n  print(1)\n}\n') || fail "check changed bad.marv"
# in place: the file is rewritten, nothing is printed
"$MARVIN" fmt --json bad.marv >out 2>err; [[ $? == 0 && ! -s out ]] || fail "in place: $(cat out err)"
cmp -s bad.marv good.marv || fail "in place: bad.marv not formatted"
"$MARVIN" fmt --json --stdout good.marv >out 2>err; [[ $? == 2 ]] || fail "--json --stdout: status"
exit 0
