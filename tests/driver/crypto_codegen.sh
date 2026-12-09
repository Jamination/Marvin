# What std.crypto and the prelude promise about their machine code, read in `--emit-asm`
# (x86-64, optimised):
# - load_be32 / store_le64 are one load or store (and a bswap): no byte loop;
# - addc and subb have no branch (add or sub, setc);
# - const_time_eq branches only on lengths and the index: every conditional jump in it follows
#   a 64-bit compare or test (of a length, an index or a count), never one of the bytes;
# - secure_wipe of a local key that is dead afterwards is still called, and its body stores.
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
fail() { echo "FAIL: $*"; exit 1; }
cat > p.marv <<'EOF2'
use std.crypto
noinline fn rd(s: []u8, i: i64) -> u32 {
    return load_be32(s, i)
}
noinline fn wr(s: []u8, i: i64, v: u64) {
    store_le64(s, i, v)
}
noinline fn ac(a: u64, b: u64, c: u64) -> (u64, u64) {
    return addc(a, b, c)
}
noinline fn sb(a: u64, b: u64, c: u64) -> (u64, u64) {
    return subb(a, b, c)
}
noinline fn derive(seed: u64) -> u64 {
    key: [32]u8
    for i in 0..32 {
        key[i] = u8(seed >> u64(i % 8))
    }
    d := sha256(key[..])
    secure_wipe(key[..])
    return u64(d[0])
}
fn main() {
    b := []u8{1, 2, 3, 4, 5, 6, 7, 8, 9}
    wr(b, 1, 7)
    print(rd(b, 1), ac(1, 2, 1), sb(1, 2, 0), derive(9), const_time_eq("abc", "abd"))
}
EOF2
"$MARVIN" build --emit-asm p.marv -o p >p.s 2>err || fail "build: $(cat err)"
"$MARVIN" build --emit-ir p.marv -o p >p.ir 2>err || fail "build: $(cat err)"
./p >out || fail "run"
[[ $(cat out) == "117440512 (4, 0) (18446744073709551615, 1) 73 false" ]] || fail "output: $(cat out)"
python3 - p.s p.ir <<'PY' || fail "machine code"
import re, sys
funcs, order, cur = {}, [], None
for line in open(sys.argv[1]):
    m = re.match(r'^([A-Za-z_][\w.~\[\]@:()*, ]*):$', line.rstrip('\n'))
    if m:
        cur = m.group(1); order.append(cur); funcs[cur] = []
    elif cur and line.startswith('    '):
        funcs[cur].append(line.strip())
bad = 0
def no(cond, what):
    global bad
    if cond:
        print(what); bad = 1
def ops(f):
    return [i.split()[0] for i in funcs[f]]
# the bounds checks branch before the access; the access itself is one instruction
rd = funcs['rd']
no(sum(1 for i in rd if i.startswith('mov') and '[' in i) != 1 or not any(i.startswith('bswap') for i in rd), 'load_be32: ' + '; '.join(rd))
wr = funcs['wr']
no(sum(1 for i in wr if i.startswith('mov') and i.split()[1].startswith('[')) != 1, 'store_le64: ' + '; '.join(wr))
for f in ('ac', 'sb'):
    no(any(o.startswith('jcc') or o.startswith('jmp') for o in ops(f)), f + ' branches: ' + '; '.join(funcs[f]))
ct = funcs['const_time_eq']
for k, i in enumerate(ct):
    if i.startswith('jcc'):
        prev = ct[k - 1].split()[0] if k > 0 else ''
        no(prev not in ('cmp8', 'test8'), 'const_time_eq: a jump after ' + (ct[k - 1] if k > 0 else '?'))
no(not any(o.startswith('xor') for o in ops('const_time_eq')) and not any(o.startswith('sse') for o in ops('const_time_eq')), 'const_time_eq: no xor')
# (calls name functions by number: the IR gives the number of secure_wipe)
ids = re.findall(r'@(f\d+)\(secure_wipe\)', open(sys.argv[2]).read())
wipe = ids[0] if ids else '?'

no(not any(i == 'call0 ' + wipe for i in funcs['derive']), 'derive does not call secure_wipe (' + wipe + '): ' + '; '.join(funcs['derive']))
no(not any(o.startswith('repstos') for o in ops('secure_wipe')) or not any(o.startswith('mfence') for o in ops('secure_wipe')), 'secure_wipe: ' + '; '.join(funcs['secure_wipe']))
sys.exit(bad)
PY
exit 0
