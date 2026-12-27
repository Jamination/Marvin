# AMD64 register exhaustion, mixed results and hidden result pointers.
set -eu
compiler=$(realpath "$1")
mkdir -p "$2"
cd "$2"
cat >records.c <<'C'
#include <stdarg.h>
#include <stdint.h>
typedef struct { double x, y; } DD;
typedef struct { int64_t i; double d; } ID;
typedef struct { double d; int64_t i; } DI;
typedef struct { float xy[2]; } Pair;
typedef struct { Pair p[2]; } Color;
typedef struct { uint8_t data[257]; } Large;

// Only one SSE register is left. The DD goes entirely on the stack,
// leaving xmm7 for the scalar after it.
double full_sse(double a, double b, double c, double d, double e, double f, double g,
                DD both, double last, float stack) {
    return a+b+c+d+e+f+g + 2*both.x + 3*both.y + 4*last + 5*stack;
}
// No integer register is left. The DI cannot consume an SSE register.
ID full_gp(int a, int b, int c, int d, int e, int f, DI both, double last) {
    return (ID){a+b+c+d+e+f+both.i, 2*both.d + last};
}
DI reverse(ID v) { return (DI){v.d+1, v.i+2}; }
Color rotate(Color v) { return (Color){{v.p[1], v.p[0]}}; }
Large copy(int a, int b, int c, int d, int e, int f, Large input, int tail) {
    input.data[256] += a+b+c+d+e+f+tail;
    return input;
}
double named(Color color, int n, ...) {
    va_list args;
    va_start(args,n);
    double total = color.p[1].xy[1];
    for (int i=0; i<n; ++i) total += va_arg(args,double);
    va_end(args);
    return total;
}
typedef struct __attribute__((packed)) { uint8_t a; int32_t b; } Wire;
typedef struct __attribute__((packed)) { int32_t a; uint8_t b; } Tiny;
typedef float F4 __attribute__((vector_size(16)));
typedef float F2 __attribute__((vector_size(8)));
typedef struct { F4 v; } Wide;
typedef struct { int32_t a; F2 v; } Small;
typedef struct { uint8_t tag; F4 v[2]; } Big;
typedef struct { uint8_t tag; Tiny t; } Nested;
Nested nested(Nested n) { n.t.a += n.tag; return n; }
Wide rotation(Wide w) { w.v[3] += w.v[0]; return w; }
Wire wire(Wire w, int x) { w.b += x; return w; }
Tiny tiny(Tiny t) { t.b += t.a; return t; }
Wide wide(Wide w, float y) { w.v += (F4){y,2,3,4}; return w; }
Small small(Small s) { s.v += (F2){s.a,2}; return s; }
Big big(Big b) { b.v[1] += b.v[0]; return b; }
double read_pair(double (*f)(DD)) { return f ? f((DD){12,3}) : -1; }
typedef ID (*Callback)(DI, DD);
ID invoke(Callback f, Callback g) { return f && f == g ? f((DI){2.5,3}, (DD){4,5}) : (ID){0,0}; }
Wire packed_cb(Wire (*f)(Wire,int)) { return f((Wire){7,12345},6); }
Wide vector_cb(Wide (*f)(Wide, float)) { return f((Wide){{9,8,7,6}},3); }
Large large_cb(Large (*f)(int,int,int,int,int,int,Large,int)) {
    Large v = {{9}};
    return f(1,2,3,4,5,6,v,7);
}
#define MANY double a,double b,double c,double d,double e,double f,double g,double h,double i,Wide w,int j
double spill(MANY) { return a+b+c+d+e+f+g+h+i+w.v[0]+w.v[3]+j; }
double spill_cb(double (*cb)(MANY)) { return cb(1,2,3,4,5,6,7,8,9,(Wide){{10,11,12,13}},14); }
C
cat >records.marv <<'MARV'
struct DD { x: f64, y: f64 }
struct ID { i: i64, d: f64 }
struct DI { d: f64, i: i64 }
struct Pair { xy: [2]f32 }
struct Color { p: [2]Pair }
struct Large { data: [257]u8 }
extern "librecords.so" fn full_sse(a: f64,b: f64,c: f64,d: f64,e: f64,f: f64,g: f64,both: DD,last: f64,stack: f32) -> f64
extern "librecords.so" fn full_gp(a: i32,b: i32,c: i32,d: i32,e: i32,f: i32,both: DI,last: f64) -> ID
extern "librecords.so" fn reverse(v: ID) -> DI
extern "librecords.so" fn rotate(v: Color) -> Color
extern "librecords.so" fn copy(a: i32,b: i32,c: i32,d: i32,e: i32,f: i32,input: Large,tail: i32) -> Large
extern "librecords.so" fn named(color: Color, n: i32, ...) -> f64
struct Wire packed { a: u8, b: i32 }
struct Tiny packed { a: i32, b: u8 }
struct Wide simd { v: vec4 }
struct Small simd { a: i32, v: vec2 }
struct Big simd { tag: u8, v: [2]vec4 }
struct Nested { tag: u8, t: Tiny }
struct Rotation simd { v: quat }
extern "librecords.so" fn nested(n: Nested) -> Nested
extern "librecords.so" fn rotation(w: Rotation) -> Rotation
extern "librecords.so" fn wire(w: Wire, x: i32) -> Wire
extern "librecords.so" fn tiny(t: Tiny) -> Tiny
extern "librecords.so" fn wide(w: Wide, y: f32) -> Wide
extern "librecords.so" fn small(s: Small) -> Small
extern "librecords.so" fn big(b: Big) -> Big
extern "librecords.so" fn read_pair(f: fn(DD) -> f64) -> f64
extern "librecords.so" fn invoke(f: fn(DI, DD) -> ID, g: fn(DI, DD) -> ID) -> ID
extern "librecords.so" fn packed_cb(f: fn(Wire, i32) -> Wire) -> Wire
extern "librecords.so" fn vector_cb(f: fn(Wide, f32) -> Wide) -> Wide
extern "librecords.so" fn large_cb(f: fn(i32,i32,i32,i32,i32,i32,Large,i32) -> Large) -> Large
extern "librecords.so" fn spill(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,g:f64,h:f64,i:f64,w:Wide,j:i32) -> f64
extern "librecords.so" fn spill_cb(cb: fn(f64,f64,f64,f64,f64,f64,f64,f64,f64,Wide,i32) -> f64) -> f64
fn combine(x: DI, y: DD) -> ID { return ID{x.i+1,x.d+y.x+2*y.y} }
fn modify(w: Wire, x: i32) -> Wire { return Wire{w.a+1,w.b+x} }
fn transform(w: Wide, x: f32) -> Wide { return Wide{w.v*x} }
fn large_result(a:i32,b:i32,c:i32,d:i32,e:i32,f:i32,v:Large,g:i32) -> Large {
    v.data[256] = u8(a+b+c+d+e+f+g)
    return v
}
fn spilled(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,g:f64,h:f64,i:f64,w:Wide,j:i32) -> f64 {
    return a+b+c+d+e+f+g+h+i+f64(w.v.x)+f64(w.v.w)+f64(j)
}
fn advanced() {
    assert (sizeof[Wire]() == 5 && sizeof[Tiny]() == 5)
    assert (nested(Nested{3,Tiny{12345,2}}).t.a == 12348)
    assert (rotation(Rotation{quat(1,2,3,4)}).v.w == 5)
    w := wire(Wire{7,12345},6)
    assert (w.a == 7 && w.b == 12351)
    assert (tiny(Tiny{4,8}).b == 12)
    x := wide(Wide{vec4(1,2,3,4)},9)
    assert (x.v == vec4(10,4,6,8))
    assert (small(Small{5,vec2(1,2)}).v == vec2(6,4))
    assert (sizeof[Big]() == 48)
    b := big(Big{42,[2]vec4{vec4(1,2,3,4),vec4(5,6,7,8)}})
    assert (b.tag == 42 && b.v[1] == vec4(6,8,10,12))
    assert (spill(1,2,3,4,5,6,7,8,9,Wide{vec4(10,11,12,13)},14) == 82)
    assert (read_pair(fn(d: DD) -> f64 { return d.x-d.y }) == 9)
    assert (read_pair(nil) == -1)
    z := invoke(combine,combine)
    assert (z.i == 4 && z.d == 16.5)
    assert (combine(DI{2,3}, DD{1,2}).d == 7)
    p := packed_cb(modify)
    assert (p.a == 8 && p.b == 12351)
    assert (vector_cb(transform).v == vec4(27,24,21,18))
    l := large_cb(large_result)
    assert (l.data[0] == 9 && l.data[256] == 28)
    assert (spill_cb(spilled) == 82)
}
fn main() {
    advanced()
    assert (full_sse(1,2,3,4,5,6,7,DD{8,9},10,11) == 166)
    mixed := full_gp(1,2,3,4,5,6,DI{1.25,100},2.75)
    assert (mixed.i == 121 && mixed.d == 5.25)
    assert (reverse(mixed).i == 123)
    assert (reverse(mixed).d == 6.25)
    c := Color{[2]Pair{Pair{[2]f32{1,2}}, Pair{[2]f32{3,4}}}}
    assert (rotate(c).p[1].xy[1] == 2)
    assert (rotate(c).p[0].xy[0] == 3)
    assert (named(c, 8, 1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0) == 40)
    src: Large
    src.data[0] = 42
    src.data[256] = 100
    dst := copy(1,2,3,4,5,6,src,7)
    assert (dst.data[0] == 42 && dst.data[256] == 128 && src.data[256] == 100)
}
MARV
for cc in clang gcc; do
    command -v "$cc" >/dev/null || continue
    "$cc" -shared -fPIC -O2 records.c -o librecords.so
    for level in -O0 -O1 -O2; do
        "$compiler" build "$level" records.marv -o records
        LD_LIBRARY_PATH="$PWD" ./records
    done
done

# An ordinary function variable carries the Marvin ABI. Never hand it to C
# as an aggregate callback without a known target for the adapter.
cat >invalid.marv <<'MARV'
struct Pair { a: f32, b: f32 }
struct Invalid { v: vec3 }
extern "librecords.so" fn register(f: fn(Pair))
extern "librecords.so" fn unsupported(f: fn(Invalid))
fn sink(p: Pair) {}
fn main() {
    f := sink
    register(f)
    indirect := register
    unsupported(fn(v: Invalid) {})
}
MARV
if "$compiler" check --json invalid.marv >errors.json; then exit 1; fi
grep -q 'pass a named or anonymous function directly' errors.json
grep -q 'C-compatible parameters and result' errors.json
grep -q 'E0901' errors.json
grep -q 'takes an aggregate callback' errors.json
