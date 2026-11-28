#!/bin/bash
# Builds the compiler from its Marvin sources (src/main.marv) with itself.
#
#   ./build.sh            seed compiler -> stage 1 -> stage 2 -> stage 3; stages 2 and 3 must be
#                         byte-identical (the compiler reproduces itself); installs build/marvin,
#                         and build/marvin.exe: the same compiler for Windows (built by stage 2
#                         while it builds stage 3); then builds the test runner tests/run.marv
#                         with it: build/marvtest and build/marvtest.exe
#   ./build.sh --quick    seed compiler -> build/marvin only (no self-check, no build/marvin.exe), and
#                         build/marvtest
#   ./build.sh --reseed   after a full build, also replaces the seeds (bootstrap/marvin and, for
#                         build.bat on Windows, bootstrap/marvin.exe) with the new compilers
#   ./build.sh --windows-check
#                         after a full build, runs build/marvin.exe under Wine (in $WINEPREFIX,
#                         default tmp/win/prefix-tests; no display): it must build itself
#                         byte for byte (build/marvin.exe) and the Linux compiler (build/marvin)
#
# The seed is bootstrap/marvin, a committed build of an earlier version of this same compiler
# (override with MARVIN_SEED=/path/to/marvin). No other tool takes part in building the compiler.
# build.bat is the same script for Windows (seed bootstrap/marvin.exe); both produce byte-identical
# compilers.
set -u
cd "$(dirname "$0")" || exit 2
SEED=${MARVIN_SEED:-bootstrap/marvin}
mode=
wincheck=0
for a in "$@"; do
  case $a in
    --quick|--reseed) mode=$a ;;
    --windows-check) wincheck=1 ;;
    *) echo "usage: ./build.sh [--quick | --reseed] [--windows-check]"; exit 2 ;;
  esac
done
[[ $mode == --quick && $wincheck == 1 ]] && { echo "build: --windows-check needs a full build"; exit 2; }
mkdir -p build
[[ -x $SEED ]] || { echo "build: no seed compiler at $SEED"; exit 1; }
# the test runner (tests/run.sh starts it), built by the new compiler: $1 = its file, $2... =
# compiler options. Built under another name, then moved over the old one (Linux replaces a
# running program's file; build.bat does the same in its way): one with the same bytes is left
# as it is (only touched, so that tests/run.sh does not rebuild it)
runner() {
  local out=$1; shift
  if ! build/marvin build "$@" tests/run.marv -o "$out.new"; then
    rm -f "$out.new"
    echo "build: FAIL: build/marvin does not compile the test runner tests/run.marv"; exit 1
  fi
  if cmp -s "$out.new" "$out"; then
    rm -f "$out.new"; touch "$out"
  elif ! mv "$out.new" "$out"; then
    echo "build: FAIL: cannot replace $out"; exit 1
  fi
}
# the sources name the standard library relative to src/, so build from the repository root
if ! "$SEED" build src/main.marv -o build/marvin-stage1; then echo "build: the seed compiler failed"; exit 1; fi
if [[ $mode == --quick ]]; then
  mv build/marvin-stage1 build/marvin
  runner build/marvtest
  echo "build: build/marvin (quick, not self-checked)"
  exit 0
fi
if ! build/marvin-stage1 build src/main.marv -o build/marvin-stage2; then echo "build: stage 1 failed to compile the compiler"; exit 1; fi
# the Windows compiler, at the same time as stage 3
build/marvin-stage2 build --target windows src/main.marv -o build/marvin.exe.new &
win=$!
if ! build/marvin-stage2 build src/main.marv -o build/marvin-stage3; then echo "build: stage 2 failed to compile the compiler"; wait $win; exit 1; fi
if ! wait $win; then echo "build: stage 2 failed to compile the compiler for Windows"; exit 1; fi
if ! cmp -s build/marvin-stage2 build/marvin-stage3; then
  echo "build: FAIL: stage 2 and stage 3 differ (the compiler does not reproduce itself)"
  exit 1
fi
cp build/marvin-stage2 build/marvin.new && mv build/marvin.new build/marvin
mv build/marvin.exe.new build/marvin.exe
rm -f build/marvin-stage1 build/marvin-stage2 build/marvin-stage3
runner build/marvtest
runner build/marvtest.exe --target windows
echo "build: build/marvin ($(wc -c <build/marvin) bytes), self-compiled, stages 2 and 3 identical; build/marvin.exe ($(wc -c <build/marvin.exe) bytes)"
if [[ $mode == --reseed ]]; then
  mkdir -p bootstrap
  cp build/marvin bootstrap/marvin
  cp build/marvin.exe bootstrap/marvin.exe
  echo "build: bootstrap/marvin and bootstrap/marvin.exe updated"
fi
if [[ $wincheck == 1 ]]; then
  command -v wine >/dev/null || { echo "build: --windows-check needs wine"; exit 1; }
  export WINEPREFIX=${WINEPREFIX:-$PWD/tmp/win/prefix-tests}
  export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree=;mshtml="
  unset DISPLAY WAYLAND_DISPLAY
  [[ -d $WINEPREFIX ]] || { mkdir -p "$WINEPREFIX" && wineboot -i >/dev/null 2>&1; }
  wineserver -p
  wine cmd /c exit >/dev/null 2>&1
  ok=1
  if ! wine build/marvin.exe build --target windows src/main.marv -o build/marvin-win2.exe || ! cmp -s build/marvin.exe build/marvin-win2.exe; then
    echo "build: FAIL: build/marvin.exe under Wine does not reproduce itself"; ok=0
  fi
  if ! wine build/marvin.exe build --target linux src/main.marv -o build/marvin-win-linux || ! cmp -s build/marvin build/marvin-win-linux; then
    echo "build: FAIL: build/marvin.exe under Wine does not build build/marvin"; ok=0
  fi
  wineserver -k
  rm -f build/marvin-win2.exe build/marvin-win-linux
  [[ $ok == 1 ]] || exit 1
  echo "build: build/marvin.exe under Wine builds itself and build/marvin byte for byte"
fi
