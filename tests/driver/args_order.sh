# Options may stand before the command and the file; `--only F` alone checks F; a command line
# without a source file says what is missing instead of printing only the usage text.
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
printf 'fn main() {\n    x := 1\n}\n' >a.marv
"$MARVIN" -W check a.marv >out 2>&1; [[ $? == 0 ]] || fail "-W check: $(cat out)"
grep -q "unused" out || fail "-W before the command was ignored: $(cat out)"
"$MARVIN" check -W --only a.marv a.marv >out 2>&1 || fail "check -W --only a a: $(cat out)"
grep -q "unused" out || fail "--only a a: $(cat out)"
"$MARVIN" check -W --only a.marv >out 2>&1 || fail "check -W --only a: $(cat out)"
grep -q "unused" out || fail "--only a alone: $(cat out)"
"$MARVIN" --json -W check a.marv >out 2>&1 || fail "--json -W check"
grep -q '"severity":"warning"' out || fail "--json before the command: $(cat out)"
"$MARVIN" check -W >out 2>&1; [[ $? == 2 ]] || fail "no file: status"
grep -q "needs a source file" out || fail "no file: $(cat out)"
"$MARVIN" check -W --only a.marv --only b.marv >out 2>&1; [[ $? == 2 ]] || fail "two --only, no file: status"
grep -q "give the program's file too" out || fail "two --only, no file: $(cat out)"
exit 0
