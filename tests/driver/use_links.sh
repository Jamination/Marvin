# a file is included once, recognised by its identity: a hard link of an included file is the
# same file; a path through a symbolic link and `..` names the file it really reaches
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
mkdir -p real/deep top
ln -s ../real/deep top/link
printf 'fn from_real() -> i64 { 1 }\n' > real/x.marv
printf 'fn from_top() -> i64 { 2 }\n' > top/x.marv
ln real/x.marv hard.marv
# top/link/../x.marv is real/x.marv (the kernel resolves the link before ..), not top/x.marv
printf 'use "top/link/../x.marv"\nuse "top/x.marv"\nuse "hard.marv"\nuse "./real/../real/x.marv"\nfn main() { print(from_real(), from_top()) }\n' > main.marv
out=$("$MARVIN" run main.marv) || fail "does not compile: $out"
[[ "$out" == "1 2" ]] || fail "output $out"
exit 0
