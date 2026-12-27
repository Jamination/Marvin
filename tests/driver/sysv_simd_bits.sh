# Native C vector types and little-endian SysV integer bit-fields.
set -eu
compiler=$(realpath "$1")
mkdir -p "$2"
cd "$2"
cat >abi.c <<'C'
#include <stdint.h>
typedef float V2 __attribute__((vector_size(8)));
typedef float V4 __attribute__((vector_size(16)));
V2 pair(V2 a, V2 b) { return a + b; }
V4 rotate_q(V4 q) { return (V4){q[3],q[2],q[1],q[0]}; }
V4 twist(V4 a, float x) { return a + (V4){x,2,3,4}; }
V4 call4(V4 (*f)(V4, V2)) { return f((V4){1,2,3,4}, (V2){5,6}); }
#define ARGS double a,double b,double c,double d,double e,double f,double g,double h,double i,V4 v,V2 w
double spill(ARGS) { return a+b+c+d+e+f+g+h+i+v[3]+w[1]; }
double callspill(double (*cb)(ARGS)) { return cb(1,2,3,4,5,6,7,8,9,(V4){10,11,12,13},(V2){14,15}); }
typedef struct { unsigned x:3; signed y:12; _Bool z:1; uint8_t tail; } Flags;
typedef struct __attribute__((packed)) { uint8_t tag:3; uint64_t big:64; uint8_t end:5; } Packed;
typedef struct { uint8_t head; unsigned a:22; unsigned b:7; int c:11; double d; } Mixed;
_Static_assert(sizeof(Flags)==4 && sizeof(Packed)==9 && sizeof(Mixed)==16, "record layout");
typedef struct { uint8_t low:3; unsigned :5; unsigned :0; uint8_t high:3; } Pad;
Pad swap_pad(Pad p) { return (Pad){p.high,p.low}; }
Flags update(Flags v) { v.x++; v.y-=3; v.z=!v.z; v.tail++; return v; }
Packed adjust(Packed p) { p.big-=15; p.tag++; return p; }
Mixed mix(Mixed v) { v.a+=v.head; v.b+=5; v.c-=6; v.d+=7; return v; }
Flags invoke(Flags (*fn)(Flags)) { return fn((Flags){3,-400,1,9}); }
#ifdef __clang__
typedef float V3 __attribute__((ext_vector_type(3)));
typedef struct { V3 v; } Three;
typedef struct { int id; V3 v; int tail; } Row;
_Static_assert(sizeof(Row)==48 && sizeof(Three)==16, "vector padding");
V3 triple(V3 x) { return x+(V3){4,5,6}; }
Three three(Three x) { x.v*=2; return x; }
Row row(Row r) { r.v+=r.id; r.tail+=1; return r; }
Three call3(Three (*cb)(V3)) { return cb((V3){7,8,9}); }
#endif
C
cat >abi.marv <<'MARV'
struct Pad { low: u8: 3, _: u32: 5, _: u32: 0, high: u8: 3 }
struct Flags { x: u32: 3, y: i32: 12, z: bool: 1, tail: u8 }
struct Packed packed { tag: u8: 3, big: u64: 64, end: u8: 5 }
struct Mixed { head: u8, a: u32: 22, b: u32: 7, c: i32: 11, d: f64 }
extern "libabi.so" fn pair(a: vec2, b: vec2) -> vec2
extern "libabi.so" fn swap_pad(p: Pad) -> Pad
extern "libabi.so" fn rotate_q(q: quat) -> quat
extern "libabi.so" fn twist(a: vec4, x: f32) -> vec4
extern "libabi.so" fn call4(f: fn(vec4, vec2) -> vec4) -> vec4
extern "libabi.so" fn spill(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,g:f64,h:f64,i:f64,v:vec4,w:vec2) -> f64
extern "libabi.so" fn callspill(cb: fn(f64,f64,f64,f64,f64,f64,f64,f64,f64,vec4,vec2) -> f64) -> f64
extern "libabi.so" fn update(v: Flags) -> Flags
extern "libabi.so" fn adjust(v: Packed) -> Packed
extern "libabi.so" fn mix(v: Mixed) -> Mixed
extern "libabi.so" fn invoke(f: fn(Flags) -> Flags) -> Flags
fn sum(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,g:f64,h:f64,i:f64,v:vec4,w:vec2) -> f64 {
    return a+b+c+d+e+f+g+h+i+f64(v.w)+f64(w.y)
}
fn main() {
    assert (rotate_q(quat(1,2,3,4)) == quat(4,3,2,1))
    assert (swap_pad(Pad{2,5}) == Pad{5,2})
    assert (pair(vec2(1,2), vec2(3,4)) == vec2(4,6))
    assert (twist(vec4(1,2,3,4),9) == vec4(10,4,6,8))
    assert (call4(fn(a:vec4,b:vec2) -> vec4 { return a+vec4(b,b) }) == vec4(6,8,8,10))
    assert (spill(1,2,3,4,5,6,7,8,9,vec4(10,11,12,13),vec2(14,15)) == 73)
    assert (callspill(sum) == 73)
    assert (update(Flags{5,-1000,true,99}) == Flags{6,-1003,false,100})
    assert (adjust(Packed{3,0xFEDCBA9876543210,25}) == Packed{4,0xFEDCBA9876543201,25})
    assert (mix(Mixed{7,4100000,110,-500,2.5}) == Mixed{7,4100007,115,-506,9.5})
    assert (invoke(fn(v: Flags) -> Flags { v.y += 5; return v }) == Flags{3,-395,true,9})
    check_three()
}
MARV
cat >three <<'MARV'
struct Three simd { v: vec3 }
struct Row simd { id: i32, v: vec3, tail: i32 }
extern "libabi.so" fn triple(x: vec3) -> vec3
extern "libabi.so" fn three(x: Three) -> Three
extern "libabi.so" fn row(x: Row) -> Row
extern "libabi.so" fn call3(cb: fn(vec3) -> Three) -> Three
fn check_three() {
    assert (sizeof[vec3]() == 12 && sizeof[Three]() == 16 && sizeof[Row]() == 48)
    assert (offsetof[Row](v) == 16 && offsetof[Row](tail) == 32)
    assert (triple(vec3(1,2,3)) == vec3(5,7,9))
    assert (three(Three{vec3(2,3,4)}).v == vec3(4,6,8))
    assert (row(Row{7,vec3(1,2,3),9}) == Row{7,vec3(8,9,10),10})
    assert (call3(fn(x:vec3) -> Three { return Three{x*2} }).v == vec3(14,16,18))
}
MARV
for cc in clang gcc; do
    command -v "$cc" >/dev/null || continue
    "$cc" -shared -fPIC -O2 abi.c -o libabi.so
    cp abi.marv run.marv
    if [ "$cc" = clang ]; then cat three >>run.marv; else echo 'fn check_three() {}' >>run.marv; fi
    for level in -O0 -O1 -O2; do
        "$compiler" build "$level" run.marv -o run
        LD_LIBRARY_PATH="$PWD" ./run
    done
done
