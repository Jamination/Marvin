# -o must never replace a source file of the program (also through a link); a binary input is
# one error, not one per byte
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
printf 'use "lib.marv"\nfn main() -> i64 { lib() }\n' > main.marv
printf 'fn lib() -> i64 { 3 }\n' > lib.marv
cp main.marv main.orig
"$MARVIN" build main.marv -o main.marv 2>err; [[ $? == 1 ]] || fail "-o main.marv: exit status"
grep -q "is the source file" err || fail "-o main.marv: message"; cmp -s main.marv main.orig || fail "main.marv was replaced"
"$MARVIN" build main.marv -o lib.marv 2>err; [[ $? == 1 ]] || fail "-o lib.marv: exit status"
ln -s main.marv link.marv
"$MARVIN" build main.marv -o link.marv 2>err; [[ $? == 1 ]] || fail "-o link.marv: exit status"
cmp -s main.marv main.orig || fail "main.marv was replaced through a link"
"$MARVIN" build main.marv -o prog || fail "build"
./prog; [[ $? == 3 ]] || fail "prog status"
"$MARVIN" check prog 2>err; [[ $? == 1 ]] || fail "binary input: exit status"
grep -q "contains NUL bytes" err || fail "binary input: message"
[[ $(wc -l <err) == 1 ]] || fail "binary input: one line"
"$MARVIN" build main.marv -o /nonexistent/dir/x 2>err; [[ $? == 1 ]] || fail "unwritable: status"
grep -q "cannot write" err || fail "unwritable: message"
"$MARVIN" build 2>/dev/null; [[ $? == 2 ]] || fail "usage status"
exit 0
