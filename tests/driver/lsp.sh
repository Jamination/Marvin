#!/usr/bin/env bash
# End-to-end test for `marvin lsp` (LSP 3.17 JSON-RPC over stdio).
set -euo pipefail

MARVIN="$1"
TMP="$2"
WORK="$TMP/lsp_work"
rm -rf "$WORK"
mkdir -p "$WORK"

# --help exits 0
"$MARVIN" lsp --help | grep -q "usage: marvin lsp"

python3 - "$MARVIN" "$WORK" <<'PY'
import json
import os
import subprocess
import sys

marvin, work = sys.argv[1], sys.argv[2]

helper_path = os.path.join(work, "helper.marv")
main_path = os.path.join(work, "main.marv")
with open(helper_path, "w") as f:
    f.write("""// A 2D point in space.
struct Point {
    x: i64
    y: i64
}

// Color choices.
enum Color {
    Red,
    Green,
    Blue,
}

// Adds two points together.
fn add_points(a: Point, b: Point) -> Point {
    return Point{x: a.x + b.x, y: a.y + b.y}
}

// Scales a point by k.
fn scale(p: Point, k: i64) -> Point {
    return Point{x: p.x * k, y: p.y * k}
}
""")

main_src = """use "helper.marv"

// Computes a sample result.
fn compute(n: i64) -> i64 {
    unused_val := 99
    p := Point{x: n, y: 2}
    q := p.scale(3)
    c := Color.Green
    _ := c
    r := add_points(p, q)
    return r.x + r.y
}

fn main() {
    print(compute(5))
}
"""
with open(main_path, "w") as f:
    f.write(main_src)

def to_uri(p):
    return "file://" + os.path.abspath(p)

helper_uri = to_uri(helper_path)
main_uri = to_uri(main_path)

proc = subprocess.Popen(
    [marvin, "lsp"],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
)

def send(obj):
    raw = json.dumps(obj).encode("utf-8")
    hdr = f"Content-Length: {len(raw)}\r\n\r\n".encode("ascii")
    proc.stdin.write(hdr + raw)
    proc.stdin.flush()

def recv():
    clen = None
    while True:
        line = proc.stdout.readline()
        if not line:
            raise RuntimeError("EOF from marvin lsp")
        s = line.decode("ascii").strip()
        if s == "":
            if clen is not None:
                break
            continue
        if s.lower().startswith("content-length:"):
            clen = int(s.split(":", 1)[1].strip())
    body = proc.stdout.read(clen)
    return json.loads(body.decode("utf-8"))

def request(req_id, method, params):
    send({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params})
    while True:
        msg = recv()
        if msg.get("id") == req_id:
            return msg

# 1. initialize
res = request(1, "initialize", {"rootUri": to_uri(work), "capabilities": {}})
assert "result" in res, res
caps = res["result"]["capabilities"]
assert caps["hoverProvider"] is True
assert caps["definitionProvider"] is True
assert caps["referencesProvider"] is True
assert caps["documentSymbolProvider"] is True
assert caps["documentFormattingProvider"] is True
assert res["result"]["serverInfo"]["name"] == "marvin"
send({"jsonrpc": "2.0", "method": "initialized", "params": {}})

# 2. didOpen -> expect publishDiagnostics with unused variable warning (severity 2)
send({
    "jsonrpc": "2.0",
    "method": "textDocument/didOpen",
    "params": {"textDocument": {"uri": main_uri, "languageId": "al", "version": 1, "text": main_src}},
})
diag_msg = recv()
assert diag_msg["method"] == "textDocument/publishDiagnostics", diag_msg
diags = diag_msg["params"]["diagnostics"]
assert any(d["severity"] == 2 and "unused_val" in d["message"] for d in diags), diags
assert not any(d["severity"] == 1 for d in diags), diags

# 3. documentSymbol on helper.marv
send({
    "jsonrpc": "2.0",
    "method": "textDocument/didOpen",
    "params": {"textDocument": {"uri": helper_uri, "languageId": "al", "version": 1, "text": open(helper_path).read()}},
})
hdiag = recv()
assert hdiag["params"]["diagnostics"] == [], hdiag

sym_res = request(2, "textDocument/documentSymbol", {"textDocument": {"uri": helper_uri}})
syms = sym_res["result"]
sym_names = [s["name"] for s in syms]
assert "Point" in sym_names and "Color" in sym_names and "add_points" in sym_names and "scale" in sym_names, syms
pt_sym = [s for s in syms if s["name"] == "Point"][0]
assert [c["name"] for c in pt_sym["children"]] == ["x", "y"], pt_sym

# 3b. workspace/symbol: declarations of every file under the root, by a part of the name
assert caps["workspaceSymbolProvider"] is True
ws = request(20, "workspace/symbol", {"query": "POINT"})["result"]
ws_names = sorted(s["name"] for s in ws)
assert ws_names == ["Point", "add_points"], ws
assert all(s["location"]["uri"] == helper_uri for s in ws), ws
ws_pt = [s for s in ws if s["name"] == "Point"][0]
assert ws_pt["kind"] == 23 and ws_pt["location"]["range"]["start"] == {"line": 1, "character": 0}, ws_pt
ws_all = [s["name"] for s in request(21, "workspace/symbol", {"query": ""})["result"]]
assert "compute" in ws_all and "scale" in ws_all and "Color" in ws_all, ws_all

# 4. hover on `add_points` call (line 9, col 10) -> signature + doc comment
hov = request(3, "textDocument/hover", {"textDocument": {"uri": main_uri}, "position": {"line": 9, "character": 12}})
assert hov["result"] is not None, hov
hov_md = hov["result"]["contents"]["value"]
assert "fn add_points(a: Point, b: Point) -> Point" in hov_md, hov_md
assert "Adds two points together." in hov_md, hov_md

# 5. hover on local variable `q` (line 9, col 24) -> type Point
hov_q = request(4, "textDocument/hover", {"textDocument": {"uri": main_uri}, "position": {"line": 9, "character": 24}})
assert hov_q["result"] is not None, hov_q
assert "Point" in hov_q["result"]["contents"]["value"], hov_q

# 6. hover on method call `p.scale(3)` (line 6, col 12) -> signature + doc comment
hov_m = request(5, "textDocument/hover", {"textDocument": {"uri": main_uri}, "position": {"line": 6, "character": 12}})
assert hov_m["result"] is not None, hov_m
assert "fn scale(p: Point, k: i64) -> Point" in hov_m["result"]["contents"]["value"], hov_m

# 7. go-to-definition on `add_points` -> helper.marv
def_res = request(6, "textDocument/definition", {"textDocument": {"uri": main_uri}, "position": {"line": 9, "character": 12}})
assert def_res["result"] is not None, def_res
assert def_res["result"]["uri"] == helper_uri, def_res

# 8. go-to-definition on `use "helper.marv"` (line 0, col 6) -> helper.marv line 0
def_use = request(7, "textDocument/definition", {"textDocument": {"uri": main_uri}, "position": {"line": 0, "character": 6}})
assert def_use["result"] is not None and def_use["result"]["uri"] == helper_uri, def_use

# 9. go-to-definition on local `p` at line 9 col 21 -> line 5 in main.marv
def_p = request(8, "textDocument/definition", {"textDocument": {"uri": main_uri}, "position": {"line": 9, "character": 21}})
assert def_p["result"] is not None, def_p
assert def_p["result"]["uri"] == main_uri and def_p["result"]["range"]["start"]["line"] == 5, def_p

# 10. references to `p` (line 9, col 21) -> declaration + uses in main.marv
ref_res = request(9, "textDocument/references", {
    "textDocument": {"uri": main_uri},
    "position": {"line": 9, "character": 21},
    "context": {"includeDeclaration": True},
})
refs = ref_res["result"]
assert len(refs) >= 3, refs

# 11. dot completion on `p.` (with trailing dot!) -> fields x, y and UFCS method scale
comp_src = main_src.replace("    return r.x + r.y", "    _ := p.\n    return r.x + r.y")
send({
    "jsonrpc": "2.0",
    "method": "textDocument/didChange",
    "params": {"textDocument": {"uri": main_uri, "version": 2}, "contentChanges": [{"text": comp_src}]},
})
_ = recv()  # diagnostics for trailing dot
comp_dot = request(10, "textDocument/completion", {"textDocument": {"uri": main_uri}, "position": {"line": 10, "character": 11}})
labels = {it["label"] for it in comp_dot["result"]}
assert {"x", "y", "scale"}.issubset(labels), labels

# 12. enum dot completion on `Color.`
enum_src = main_src.replace("    return r.x + r.y", "    _ := Color.\n    return r.x + r.y")
send({
    "jsonrpc": "2.0",
    "method": "textDocument/didChange",
    "params": {"textDocument": {"uri": main_uri, "version": 3}, "contentChanges": [{"text": enum_src}]},
})
_ = recv()
comp_enum = request(11, "textDocument/completion", {"textDocument": {"uri": main_uri}, "position": {"line": 10, "character": 15}})
elabels = {it["label"] for it in comp_enum["result"]}
assert {"Red", "Green", "Blue"}.issubset(elabels), elabels

# 13. `use std.` module completion
std_src = "use std.cr\n" + main_src
send({
    "jsonrpc": "2.0",
    "method": "textDocument/didChange",
    "params": {"textDocument": {"uri": main_uri, "version": 4}, "contentChanges": [{"text": std_src}]},
})
_ = recv()
comp_std = request(12, "textDocument/completion", {"textDocument": {"uri": main_uri}, "position": {"line": 0, "character": 10}})
slabels = [it["label"] for it in comp_std["result"]]
assert "crypto" in slabels, slabels

# 14. signatureHelp inside `add_points(p, ` -> activeParameter == 1
send({
    "jsonrpc": "2.0",
    "method": "textDocument/didChange",
    "params": {"textDocument": {"uri": main_uri, "version": 5}, "contentChanges": [{"text": main_src}]},
})
_ = recv()
sig_res = request(13, "textDocument/signatureHelp", {"textDocument": {"uri": main_uri}, "position": {"line": 9, "character": 24}})
assert sig_res["result"] is not None, sig_res
assert sig_res["result"]["activeParameter"] == 1, sig_res
assert "add_points" in sig_res["result"]["signatures"][0]["label"], sig_res

# 15. formatting on unformatted code
unfmt = "fn main(){\nprint(  1+2 )\n}\n"
send({
    "jsonrpc": "2.0",
    "method": "textDocument/didChange",
    "params": {"textDocument": {"uri": main_uri, "version": 6}, "contentChanges": [{"text": unfmt}]},
})
_ = recv()
fmt_res = request(14, "textDocument/formatting", {"textDocument": {"uri": main_uri}, "options": {"tabSize": 4, "insertSpaces": True}})
edits = fmt_res["result"]
assert len(edits) == 1 and edits[0]["newText"] == "fn main() {\n    print(1 + 2)\n}\n", edits

# 16. Repeated edits + multi-file overlay stress check (verifies Region reclamation & stability)
for v in range(7, 27):
    send({
        "jsonrpc": "2.0",
        "method": "textDocument/didChange",
        "params": {"textDocument": {"uri": main_uri, "version": v}, "contentChanges": [{"text": f"fn main() {{\n    print({v})\n}}\n"}]},
    })
    dm = recv()
    assert dm["params"]["diagnostics"] == [], dm

# 17. didClose clears diagnostics
send({"jsonrpc": "2.0", "method": "textDocument/didClose", "params": {"textDocument": {"uri": main_uri}}})
close_dm = recv()
assert close_dm["params"]["diagnostics"] == [], close_dm

# 18. unknown method returns -32601
unk = request(15, "workspace/nonexistent", {})
assert unk["error"]["code"] == -32601, unk

# 19. shutdown + exit -> exit code 0
sd = request(16, "shutdown", {})
assert sd["result"] is None, sd
send({"jsonrpc": "2.0", "method": "exit", "params": {}})
rc = proc.wait(timeout=10)
stderr_out = proc.stderr.read().decode("utf-8", errors="replace")
assert rc == 0, f"expected exit 0, got {rc}, stderr={stderr_out}"
print("lsp_e2e_ok")
PY

# A file of a larger program is analysed as part of it, and the definitions of the built-in
# library have a file: a copy in the cache directory when no checkout is around the compiler
# (here: a copy of the compiler in a directory without std/).
PROG="$WORK/prog"
mkdir -p "$PROG/src/parts" "$WORK/away/bin" "$WORK/cache"
cp "$MARVIN" "$WORK/away/bin/marvin"
XDG_CACHE_HOME="$WORK/cache" python3 - "$WORK/away/bin/marvin" "$PROG" "$WORK/cache" <<'PY'
import json
import os
import subprocess
import sys

marvin, prog, cache = sys.argv[1], sys.argv[2], sys.argv[3]
files = {
    "src/main.marv": """use std.crypto
use "types.marv"
use "parts/sim.marv"

fn main() {
    g := Game{score: 1}
    h := sha256_new()
    print(step(&g), h.buf_len)
}
""",
    "src/types.marv": """struct Game {
    score: i64
}

priv struct Opts {
    mode: str
}

fn default_mode() -> str {
    o := Opts{mode: "auto"}
    o.mode = "x11"
    return o.mode
}

// One more point.
fn bonus(g: *Game) -> i64 {
    return g.score + 1
}
""",
    # includes nothing: `Game`, `bonus` and `sha256_new` (std.crypto) come from the program
    "src/parts/sim.marv": """fn step(g: *Game) -> i64 {
    h := sha256_new()
    return bonus(g) + h.buf_len + abs(-1)
}
""",
    # not part of the program above: on its own
    "src/alone.marv": """fn main() {
    print(1)
}
""",
}
for rel, text in files.items():
    with open(os.path.join(prog, rel), "w") as f:
        f.write(text)

def uri(rel):
    return "file://" + os.path.abspath(os.path.join(prog, rel))

proc = subprocess.Popen([marvin, "lsp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)

def send(obj):
    raw = json.dumps(obj).encode("utf-8")
    proc.stdin.write(f"Content-Length: {len(raw)}\r\n\r\n".encode("ascii") + raw)
    proc.stdin.flush()

def recv():
    clen = None
    while True:
        line = proc.stdout.readline()
        if not line:
            raise RuntimeError("EOF from marvin lsp")
        s = line.decode("ascii").strip()
        if s == "":
            if clen is not None:
                break
            continue
        if s.lower().startswith("content-length:"):
            clen = int(s.split(":", 1)[1].strip())
    return json.loads(proc.stdout.read(clen).decode("utf-8"))

def request(req_id, method, params):
    send({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params})
    while True:
        msg = recv()
        if msg.get("id") == req_id:
            return msg

def open_doc(rel):
    send({"jsonrpc": "2.0", "method": "textDocument/didOpen",
          "params": {"textDocument": {"uri": uri(rel), "languageId": "marvin", "version": 1, "text": files[rel]}}})
    msg = recv()
    assert msg["method"] == "textDocument/publishDiagnostics" and msg["params"]["uri"] == uri(rel), msg
    return msg["params"]["diagnostics"]

def definition(req_id, rel, line, col):
    return request(req_id, "textDocument/definition",
                   {"textDocument": {"uri": uri(rel)}, "position": {"line": line, "character": col}})["result"]

assert "result" in request(1, "initialize", {"rootUri": "file://" + os.path.abspath(prog), "capabilities": {}})
send({"jsonrpc": "2.0", "method": "initialized", "params": {}})

# sim.marv alone knows neither Game nor bonus: as a file of main.marv's program it has no error
assert open_doc("src/parts/sim.marv") == [], "sim.marv is not analysed as part of main.marv"
assert open_doc("src/alone.marv") == []

# `bonus` -> types.marv, which sim.marv does not include
d = definition(2, "src/parts/sim.marv", 2, 13)
assert d is not None and d["uri"] == uri("src/types.marv") and d["range"]["start"]["line"] == 15, d
# a field of a `priv` struct, written and read: the struct
open_doc("src/types.marv")
for req_id, line, col in ((30, 10, 7), (31, 11, 14)):
    d = definition(req_id, "src/types.marv", line, col)
    assert d is not None and d["uri"] == uri("src/types.marv") and d["range"]["start"]["line"] == 4, d
# `Game` in the signature
d = definition(3, "src/parts/sim.marv", 0, 14)
assert d is not None and d["uri"] == uri("src/types.marv") and d["range"]["start"]["line"] == 0, d
# hover has the doc comment of the other file
h = request(4, "textDocument/hover", {"textDocument": {"uri": uri("src/parts/sim.marv")}, "position": {"line": 2, "character": 13}})
assert "One more point." in h["result"]["contents"]["value"], h

def lib_file(d, name, decl):
    assert d is not None, f"no definition for {decl}"
    path = d["uri"][len("file://"):]
    assert path.startswith(os.path.abspath(cache) + "/marvin/lib-") and path.endswith("/" + name), d
    lines = open(path).read().split("\n")
    assert lines[d["range"]["start"]["line"]].startswith(decl), (d, lines[d["range"]["start"]["line"]])

# `sha256_new` (std.crypto, included by main.marv): the cached copy of the module, at the declaration
lib_file(definition(5, "src/parts/sim.marv", 1, 10), "std/crypto.marv", "fn sha256_new(")
# `abs`: the prelude
lib_file(definition(6, "src/parts/sim.marv", 2, 35), "prelude.marv", "fn abs")
# `use std.crypto` -> the module
open_doc("src/main.marv")
d = definition(7, "src/main.marv", 0, 9)
assert d is not None and d["uri"].endswith("/std/crypto.marv") and d["range"]["start"]["line"] == 0, d
# hover on a function of a module has its doc comment
h = request(8, "textDocument/hover", {"textDocument": {"uri": uri("src/main.marv")}, "position": {"line": 6, "character": 10}})
assert "Creates a new incremental SHA-256 hasher." in h["result"]["contents"]["value"], h

assert request(9, "shutdown", {})["result"] is None
send({"jsonrpc": "2.0", "method": "exit", "params": {}})
assert proc.wait(timeout=10) == 0
print("lsp_program_ok")
PY

# One-shot CLI semantic queries (`marvin query`)
"$MARVIN" query --help | grep -q "usage: marvin query"
"$MARVIN" query hover "$WORK/main.marv:10:13" | grep -q "fn add_points(a: Point, b: Point) -> Point"
"$MARVIN" query def "$WORK/main.marv:10:13" | grep -q "helper.marv"
"$MARVIN" query refs "$WORK/main.marv:10:22" | grep -q "main.marv"
"$MARVIN" query symbols "$WORK/helper.marv" | grep -q '"name":"Point"'
"$MARVIN" query complete "$WORK/main.marv:7:12" | grep -q '"label":"scale"'
echo "query_e2e_ok"

