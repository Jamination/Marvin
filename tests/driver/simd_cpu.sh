# Compile every level even on baseline x86 hardware. Execute only supported ISAs.
set -eu
[ "$(uname -m)" = x86_64 ] || exit 0
compiler=$(realpath "$1")
scratch=$(realpath "$2")
cd "$(dirname "$0")/../.."
src=tests/run/loop_vec_pairs.marv
"$compiler" build "$src" --cpu avx2 --emit-asm -o "$scratch/asm" >"$scratch/listing"
grep -q "vmovups .*ymm" "$scratch/listing"
"$compiler" build "$src" -o "$scratch/default" 2>"$scratch/quiet"
test ! -s "$scratch/quiet"
for cpu in generic avx avx2 native; do
    "$compiler" build "$src" --cpu "$cpu" --report-vectorization -o "$scratch/$cpu" 2>"$scratch/log"
    grep -q 'observe .*control flow' "$scratch/log"
    case "$cpu" in
        generic) cmp "$scratch/default" "$scratch/generic"
                 grep -q 'bounce .*vectorized 128 bits' "$scratch/log" ;;
        avx|avx2) grep -q 'bounce .*vectorized 256 bits' "$scratch/log"
            if [ "$cpu" = avx2 ]; then grep -q 'ints .*vectorized 256 bits' "$scratch/log"
            else grep -q 'ints .*vectorized 128 bits' "$scratch/log"; fi
            grep -qw "$cpu" /proc/cpuinfo || continue ;;
    esac
    "$scratch/$cpu" >"$scratch/out"
    cmp "$scratch/out" "${src%.marv}.out"
    for test in loop_vec loop_vec_red loop_vec_wide; do
        "$compiler" build "tests/run/$test.marv" --cpu "$cpu" -o "$scratch/test"
        "$scratch/test" >"$scratch/out"
        cmp "$scratch/out" "tests/run/$test.out"
    done
done
"$compiler" build "$src" --target windows --cpu avx2 -g -o "$scratch/win.exe"
for args in '--cpu invalid' '--cpu avx --cpu native' '--target wasm --cpu avx2' '--cpu'; do
    if "$compiler" build "$src" -o "$scratch/bad" $args >"$scratch/log" 2>&1; then exit 1; fi
    grep -qi cpu "$scratch/log"
done
