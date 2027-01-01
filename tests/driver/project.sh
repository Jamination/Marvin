# Project mode, deterministic archives, shader compilation and safe replacement.
set -eu
M=$(realpath "$1")
mkdir -p "$2"
cd "$2"
work=$(mktemp -d ./project.XXXXXXXX)
cd "$work"
"$M" new Demo --template game3d
if "$M" new Demo 2>/dev/null; then exit 1; fi
"$M" new Lib --template library
(cd Lib && "$M" test --json | grep -q '"passed":1')
"$M" new Two --template game2d
(cd Two && "$M" check --all-targets)
"$M" new Plain
(cd Plain && "$M" build && test -x build/Plain && "$M" run | grep -q 'Hello from Marvin')
cd Demo
"$M" check --all-targets
test -s build/mesh.vert.spv && test -s build/mesh.frag.spv
printf 'hello\000file' > 'assets/models/ship 1.bin'
echo license > LICENSE
"$M" package --all-targets --zip
cmp 'assets/models/ship 1.bin' 'dist/Demo-linux-x64/assets/models/ship 1.bin'
cmp LICENSE dist/Demo-windows-x64/LICENSE
test -x dist/Demo-linux-x64/Demo
test -s dist/Demo-windows-x64/Demo.exe
python3 - <<'PY'
from zipfile import ZipFile
for platform in ('linux','windows'):
    with ZipFile('dist/Demo-'+platform+'-x64.zip') as z:
        assert z.testzip() is None
        assert z.read('assets/models/ship 1.bin')==b'hello\x00file'
        assert z.read('LICENSE')==b'license\n'
        if platform=='linux': assert z.getinfo('Demo').external_attr >> 16 & 0o111
        else: assert z.read('Demo.exe')[:2]==b'MZ'
PY
cp dist/Demo-linux-x64.zip saved
"$M" package --target linux --zip
cmp saved dist/Demo-linux-x64.zip
ln -s ../LICENSE assets/link
if "$M" package --target linux 2>/dev/null; then exit 1; fi
cmp saved dist/Demo-linux-x64.zip
test ! -e dist/Demo-linux-x64/assets/link
rm assets/link
mv shaders/mesh.marv shaders/moved.marv
if "$M" build 2>/dev/null; then exit 1; fi
test ! -e build/mesh.vert.spv
mv shaders/moved.marv shaders/mesh.marv
echo 'invalid shader' > shaders/mesh.marv
if "$M" build 2>/dev/null; then exit 1; fi
cat >explicit.marv <<'MARV'
fn main() {
    assert env_get("MARVIN_CHECK_MEMORY").0=="1"
    assert env_get("MARVIN_GPU_VALIDATE").0=="1"
    assert args()[1]=="ok"
}
MARV
MARVIN_CHECK_MEMORY=0 "$M" debug explicit.marv -- ok
