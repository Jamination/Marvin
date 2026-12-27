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
fn main() {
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
