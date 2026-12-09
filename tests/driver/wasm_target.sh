#!/bin/bash
# --target wasm: what `marvin build` writes (the module, its loader, the JavaScript sides of the
# bundled modules a program uses, a page for a program with a window, and no page over an
# existing one), and, where Node.js is installed, that the programs run: one without threads,
# one with, the frame loop, an imported JavaScript function, and `marvin test`.
# $1: the compiler, $2: an empty scratch directory.
MARVIN=$1
T=$2
fail() { echo "wasm_target: $*"; exit 1; }
cd "$T" || exit 1

cat > hello.marv <<'M'
fn main() {
    print("hello ", args().len)
}
M
"$MARVIN" build --target wasm hello.marv || fail "hello does not build"
[[ -s hello.wasm && -s hello.mjs ]] || fail "hello.wasm and hello.mjs were not written"
[[ ! -e hello.html && ! -e marvin_window.mjs ]] || fail "a program without a window got a page"
[[ $(head -c 4 hello.wasm | od -An -c | tr -d ' ') == '\0asm' ]] || fail "hello.wasm is not a WebAssembly module"

cat > win.marv <<'M'
use std.window
use std.os

struct S { n: i64, sum: i64 }

fn count(out: *i64) {
    for i in 0..101 {
        *out += i
    }
}

fn frame(s: *S) -> bool {
    s.n += 1
    if s.n == 3 {
        print("frames ", s.n, " sum ", s.sum)
        return false
    }
    true
}

fn main() {
    s := new[S]()
    t, ok := thread_spawn(count, &s.sum)
    assert ok
    thread_join(&t)
    _, opened := window_open("t", 320, 200)
    print("window ", opened)
    run_frames(frame, s)
}
M
"$MARVIN" build --target wasm win.marv -o out/win.wasm 2>/dev/null && fail "built into a directory that does not exist"
mkdir out
"$MARVIN" build --target wasm win.marv -o out/win.wasm || fail "win does not build"
for f in win.wasm win.mjs win.html marvin_window.mjs; do
    [[ -s out/$f ]] || fail "out/$f was not written"
done
grep -q 'from "./win.mjs"' out/win.html || fail "the page does not load win.mjs"
echo "mine" > out/win.html
"$MARVIN" build --target wasm win.marv -o out/win.wasm || fail "win does not build again"
[[ $(cat out/win.html) == mine ]] || fail "an existing page was replaced"

cat > lib.marv <<'M'
extern "./glue.mjs" fn twice(x: i32) -> i32
extern "./glue.mjs" fn total(p: *f32, n: i32) -> f64

fn main() {
    xs := []f32{1.5, 2.5}
    print(twice(21), " ", total(ptr(xs), 2))
}
M
cat > glue.mjs <<'M'
let memory;
export function __marvin_init(m) { memory = m.memory; }
export const twice = (x) => 2 * x;
export const total = (p, n) => new Float32Array(memory.buffer, p, n).reduce((a, b) => a + b, 0);
M
"$MARVIN" build --target wasm lib.marv || fail "lib does not build"

echo 'extern "libm.so.6" fn cosf(x: f32) -> f32
fn main() { print(cosf(0.0)) }' > so.marv
"$MARVIN" build --target wasm so.marv 2> so.err && fail "a Linux library was imported"
grep -q "a library of another system" so.err || fail "the message for a Linux library: $(cat so.err)"

cat > unit.marv <<'M'
test "adds" { assert 1 + 1 == 2 }
test "fails" { assert 1 + 1 == 3 }
M

if ! command -v node > /dev/null; then
    echo "wasm_target: node is not installed: the programs were built, not run"
    exit 0
fi
[[ $(node hello.mjs a b) == "hello  3" ]] || fail "hello prints: $(node hello.mjs a b)"
got=$("$MARVIN" run --target wasm hello.marv -- x) || fail "marvin run --target wasm failed"
[[ $got == "hello  2" ]] || fail "marvin run prints: $got"
got=$(node out/win.mjs)
[[ $got == $'window  false\nframes  3  sum  5050' ]] || fail "win prints: $got"
[[ $(node lib.mjs) == "42   4.0" ]] || fail "lib prints: $(node lib.mjs)"
"$MARVIN" test --target wasm unit.marv > unit.out 2>&1
[[ $? == 1 ]] || fail "marvin test --target wasm: status of a failing test"
grep -q "ok   adds" unit.out && grep -q "FAIL fails" unit.out && grep -q "in test \"fails\"" unit.out || fail "marvin test prints: $(cat unit.out)"
exit 0
