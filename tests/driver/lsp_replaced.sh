# `marvin lsp` notices that its executable was replaced by another build (renamed over it, as
# ./build.sh does): it says so (window/showMessage, an error for the request) and ends with
# status 1, instead of answering with the old compiler's library.
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
mkdir -p bin
cp "$MARVIN" bin/marvin
printf 'fn main() {\n    print(1)\n}\n' >m.marv
python3 - "$D" <<'PY' || { echo "FAIL: lsp_replaced"; exit 1; }
import json, os, shutil, subprocess, sys
d = sys.argv[1]
exe = os.path.join(d, "bin", "marvin")
p = subprocess.Popen([exe, "lsp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
def send(o):
    b = json.dumps(o).encode()
    p.stdin.write(b"Content-Length: %d\r\n\r\n" % len(b) + b)
    p.stdin.flush()
def recv():
    n = 0
    while True:
        line = p.stdout.readline()
        if not line:
            return None
        line = line.strip()
        if not line:
            break
        if line.lower().startswith(b"content-length:"):
            n = int(line.split(b":")[1])
    return json.loads(p.stdout.read(n))
uri = "file://" + os.path.join(d, "m.marv")
send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"rootUri": "file://" + d}})
assert recv()["id"] == 1
send({"jsonrpc": "2.0", "id": 2, "method": "textDocument/hover", "params": {"textDocument": {"uri": uri}, "position": {"line": 1, "character": 5}}})
r = recv()
assert r.get("id") == 2 and "error" not in r, r
# another build renamed over the executable
shutil.copy(exe, exe + ".new")
os.rename(exe + ".new", exe)
send({"jsonrpc": "2.0", "id": 3, "method": "textDocument/hover", "params": {"textDocument": {"uri": uri}, "position": {"line": 1, "character": 5}}})
seen = []
while True:
    m = recv()
    if m is None:
        break
    seen.append(m)
st = p.wait(timeout=30)
assert st == 1, st
assert any(m.get("method") == "window/showMessage" and "was replaced" in m["params"]["message"] for m in seen), seen
assert any(m.get("id") == 3 and "error" in m for m in seen), seen
PY
exit 0
