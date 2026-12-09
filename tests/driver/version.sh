# `marvin --version` / `marvin version`: the version on the first line, the default target on the
# second, the stamp of the built-in library on the third (and, in a checkout whose library on
# disk differs, a fourth line that says so), status 0; the usage lists the option
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
for a in --version version; do
  "$MARVIN" $a >out 2>err || fail "$a: status"
  grep -qE '^marvin [0-9]+\.[0-9]+\.[0-9]+$' <(head -1 out) || fail "$a: first line: $(head -1 out)"
  grep -qE '^default target: (linux|windows) x86-64$' <(sed -n 2p out) || fail "$a: second line"
  grep -qE '^library: [0-9a-f]{12}$' <(sed -n 3p out) || fail "$a: third line: $(sed -n 3p out)"
  [[ $(wc -l <out) -le 4 && ! -s err ]] || fail "$a: extra output"
done
# a checkout whose std/ differs from the built-in library
mkdir -p co/build co/std co/src
cp "$MARVIN" co/build/marvin
if [[ -n $REPO && -f $REPO/std/crypto.marv ]]; then
  cp "$REPO"/std/*.marv co/std/
  cp "$REPO"/src/prelude*.marv co/src/
  echo "// changed" >>co/std/asset.marv
  co/build/marvin --version >out 2>&1 || fail "checkout: status"
  grep -q "^the library on disk .* is [0-9a-f]\{12\}, not the one built in" out || fail "checkout: $(cat out)"
  co/build/marvin --version --json >out 2>&1
  grep -q '"library_on_disk":"' out || fail "checkout --json: $(cat out)"
fi
"$MARVIN" 2>err; [[ $? == 2 ]] || fail "usage: status"
grep -q -- '--version' err || fail "usage does not list --version"
exit 0
