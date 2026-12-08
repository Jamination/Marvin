#!/usr/bin/env bash
# End-to-end test for editors/opencode (opencode.json + plugins/marvin-lsp.ts against live `marvin lsp`).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
MARVIN="${1:-$ROOT/build/marvin}"
if [ ! -x "$MARVIN" ]; then
    MARVIN="$(command -v marvin || true)"
fi
if [ -z "$MARVIN" ] || [ ! -x "$MARVIN" ]; then
    echo "editors/opencode/test: marvin binary not found" >&2
    exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 1. Validate editors/opencode/opencode.json
node -e '
const fs = require("node:fs");
const cfg = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
if (!cfg.lsp || !cfg.lsp.marvin) throw new Error("missing lsp.marvin");
if (JSON.stringify(cfg.lsp.marvin.command) !== JSON.stringify(["marvin", "lsp"])) {
  throw new Error("unexpected lsp.marvin.command: " + JSON.stringify(cfg.lsp.marvin.command));
}
if (!Array.isArray(cfg.lsp.marvin.extensions) || !cfg.lsp.marvin.extensions.includes(".marv")) {
  throw new Error("missing .marv extension in lsp.marvin.extensions");
}
if (!cfg.formatter || !cfg.formatter.marvin) throw new Error("missing formatter.marvin");
if (!Array.isArray(cfg.formatter.marvin.extensions) || !cfg.formatter.marvin.extensions.includes(".marv")) {
  throw new Error("missing .marv extension in formatter.marvin.extensions");
}
console.log("opencode_json_ok");
' "$ROOT/editors/opencode/opencode.json"

# 2. Execute plugins/marvin-lsp.ts directly against live `marvin lsp` via Node module hooks
WORK="$TMP/work"
mkdir -p "$WORK"

cat >"$TMP/test-plugin.mjs" <<'EOF'
import assert from "node:assert/strict"
import fs from "node:fs/promises"
import module from "node:module"
import path from "node:path"
import { pathToFileURL } from "node:url"

const [pluginFile, workDir] = process.argv.slice(2)

// Register minimal stubs for OpenCode's built-in runtime modules (`@opencode/plugin` and `effect`)
// so the unmodified plugin source executes directly against a real `marvin lsp` process.
module.registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier === "@opencode/plugin") {
      return { url: "stub:opencode-plugin", shortCircuit: true }
    }
    if (specifier === "effect") {
      return { url: "stub:effect", shortCircuit: true }
    }
    return nextResolve(specifier, context)
  },
  load(url, context, nextLoad) {
    if (url === "stub:opencode-plugin") {
      return {
        format: "module",
        shortCircuit: true,
        source: `export const Plugin = { define: (p) => p };`,
      }
    }
    if (url === "stub:effect") {
      return {
        format: "module",
        shortCircuit: true,
        source: `
          const make = (kind, extra = {}) => ({
            kind,
            ...extra,
            annotate(meta) { return make(kind, { ...extra, meta }); },
          });
          export const Schema = {
            String: make("string"),
            Number: make("number"),
            Boolean: make("boolean"),
            Unknown: make("unknown"),
            Literals: (values) => make("literals", { values }),
            optionalKey: (inner) => make("optionalKey", { inner }),
            Struct: (fields) => make("struct", { fields }),
          };
        `,
      }
    }
    return nextLoad(url, context)
  },
})

const helperPath = path.join(workDir, "helper.marv")
const mainPath = path.join(workDir, "main.marv")

await fs.writeFile(
  helperPath,
  `// A 2D point.
struct Point {
    x: i64
    y: i64
}

// Adds two points.
fn add_points(a: Point, b: Point) -> Point {
    return Point{x: a.x + b.x, y: a.y + b.y}
}
`,
)

await fs.writeFile(
  mainPath,
  `use "helper.marv"

fn compute(n: i64) -> i64 {
    unused_val := 99
    p := Point{x: n, y: 2}
    q := Point{x: 1, y: 3}
    r := add_points(p, q)
    return r.x + r.y
}

fn main() {
    print(compute(5))
}
`,
)

const mod = await import(pathToFileURL(pluginFile).href)
const plugin = mod.default
assert.equal(plugin.id, "marvin-lsp")

const registeredTools = new Map()
const afterHooks = []

const ctx = {
  location: { directory: workDir },
  tool: {
    async transform(fn) {
      fn({
        get(id) {
          return registeredTools.get(id)
        },
        add(tool) {
          registeredTools.set(tool.name, tool)
        },
      })
    },
    async hook(name, fn) {
      if (name === "execute.after") afterHooks.push(fn)
    },
  },
}

const cleanup = await plugin.setup(ctx)
assert.equal(typeof cleanup, "function")
assert.ok(registeredTools.has("marvin_lsp"), "expected marvin_lsp tool")
assert.equal(afterHooks.length, 1, "expected execute.after hook")

const tool = registeredTools.get("marvin_lsp")
const afterHook = afterHooks[0]

try {
  // diagnostics
  const diagRes = await tool.execute({ operation: "diagnostics", path: "main.marv" })
  assert.match(diagRes.content, /unused_val/, diagRes.content)

  // hover (1-based line 7, col 12 -> `add_points`)
  const hoverRes = await tool.execute({ operation: "hover", path: "main.marv", line: 7, character: 12 })
  assert.match(hoverRes.content, /fn add_points\(a: Point, b: Point\) -> Point/, hoverRes.content)

  // definition -> helper.marv
  const defRes = await tool.execute({ operation: "definition", path: "main.marv", line: 7, character: 12 })
  assert.match(defRes.content, /helper\.marv:8:/, defRes.content)

  // references on `p` (line 7, col 21)
  const refRes = await tool.execute({ operation: "references", path: "main.marv", line: 7, character: 21 })
  assert.ok(Array.isArray(refRes.output) && refRes.output.length >= 2, JSON.stringify(refRes))

  // symbols on helper.marv
  const symRes = await tool.execute({ operation: "symbols", path: "helper.marv" })
  assert.match(symRes.content, /Point/, symRes.content)
  assert.match(symRes.content, /add_points/, symRes.content)

  // signature help inside `add_points(p, q)` at `q` (line 7, col 24)
  const sigRes = await tool.execute({ operation: "signature", path: "main.marv", line: 7, character: 24 })
  assert.match(sigRes.content, /add_points/, sigRes.content)
  assert.match(sigRes.content, /active parameter: 1/, sigRes.content)

  // completion on `p.`
  const compPath = path.join(workDir, "comp.marv")
  await fs.writeFile(
    compPath,
    `use "helper.marv"
fn main() {
    p := Point{x: 1, y: 2}
    _ := p.
}
`,
  )
  const compRes = await tool.execute({ operation: "completion", path: "comp.marv", line: 4, character: 12 })
  assert.match(compRes.content, /- x/, compRes.content)
  assert.match(compRes.content, /- y/, compRes.content)

  // format on unformatted file
  const unfmtPath = path.join(workDir, "unfmt.marv")
  await fs.writeFile(unfmtPath, "fn main(){\nprint(  1+2 )\n}\n")
  const fmtRes = await tool.execute({ operation: "format", path: "unfmt.marv" })
  assert.match(fmtRes.content, /print\(1 \+ 2\)/, fmtRes.content)

  // execute.after hook appends diagnostics after edit/write on .marv
  const brokenPath = path.join(workDir, "broken.marv")
  await fs.writeFile(brokenPath, "fn main() {\n    x: i64 = \"bad\"\n    print(x)\n}\n")
  const editEvent = {
    tool: "edit",
    status: "completed",
    input: { path: "broken.marv" },
    result: { content: "Edited broken.marv" },
  }
  await afterHook(editEvent)
  assert.match(editEvent.result.content, /Marvin LSP diagnostics for broken\.marv:/, editEvent.result.content)
  assert.match(editEvent.result.content, /error/, editEvent.result.content)

  // execute.after hook handles patch tool (update + delete)
  const patchEvent = {
    tool: "patch",
    status: "completed",
    input: {
      patchText: "*** Begin Patch\n*** Update File: broken.marv\n*** Delete File: comp.marv\n*** End Patch\n",
    },
    result: { content: [{ type: "text", text: "Patched files" }] },
  }
  await afterHook(patchEvent)
  assert.equal(patchEvent.result.content.length, 2)
  assert.match(patchEvent.result.content[1].text, /Marvin LSP diagnostics for broken\.marv:/)

  // execute.after ignores non-.marv files
  const nonMarvEvent = {
    tool: "write",
    status: "completed",
    input: { path: "README.md" },
    result: { content: "Wrote README.md" },
  }
  await afterHook(nonMarvEvent)
  assert.equal(nonMarvEvent.result.content, "Wrote README.md")

  console.log("opencode_plugin_e2e_ok")
} finally {
  await cleanup()
}
EOF

MARVIN="$MARVIN" node "$TMP/test-plugin.mjs" "$ROOT/editors/opencode/plugins/marvin-lsp.ts" "$WORK"

# 3. If opencode CLI is installed, verify real OpenCode loads opencode.json + marvin-lsp.ts cleanly
if command -v opencode >/dev/null 2>&1; then
    OC_WORK="$TMP/oc_project"
    mkdir -p "$OC_WORK/.opencode/plugins"
    cp "$ROOT/editors/opencode/opencode.json" "$OC_WORK/opencode.json"
    cp "$ROOT/editors/opencode/plugins/marvin-lsp.ts" "$OC_WORK/.opencode/plugins/marvin-lsp.ts"
    LOG="$TMP/opencode.log"
    (cd "$OC_WORK" && opencode debug config --standalone >"$TMP/cfg.out" 2>>"$LOG")
    grep -q '"marvin"' "$TMP/cfg.out"
    (cd "$OC_WORK" && opencode debug agents --standalone --print-logs --log-level info >/dev/null 2>>"$LOG")
    grep -q 'loading plugin.*marvin-lsp\.ts' "$LOG"
    if grep -qi 'level=ERROR' "$LOG"; then
        cat "$LOG" >&2
        exit 1
    fi
    echo "opencode_cli_load_ok"
fi
