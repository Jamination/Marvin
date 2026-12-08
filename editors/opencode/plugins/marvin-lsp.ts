import { spawn, type ChildProcessWithoutNullStreams } from "node:child_process"
import { readFile } from "node:fs/promises"
import path from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { Plugin } from "@opencode/plugin"
import { Schema } from "effect"

const REQUEST_TIMEOUT_MS = 15_000
const DIAGNOSTICS_WAIT_MS = 3_000
const SHUTDOWN_TIMEOUT_MS = 2_000

const SEVERITY_LABEL: Record<number, string> = {
  1: "error",
  2: "warning",
  3: "info",
  4: "hint",
}

const SYMBOL_KIND_LABEL: Record<number, string> = {
  1: "file",
  2: "module",
  3: "namespace",
  4: "package",
  5: "class",
  6: "method",
  7: "property",
  8: "field",
  9: "constructor",
  10: "enum",
  11: "interface",
  12: "function",
  13: "variable",
  14: "constant",
  15: "string",
  16: "number",
  17: "boolean",
  18: "array",
  19: "object",
  20: "key",
  21: "null",
  22: "enum_member",
  23: "struct",
  24: "event",
  25: "operator",
  26: "type_param",
}

interface LspPosition {
  line: number
  character: number
}

interface LspRange {
  start: LspPosition
  end: LspPosition
}

interface LspLocation {
  uri: string
  range: LspRange
}

interface LspDiagnostic {
  range: LspRange
  severity?: number
  code?: string | number
  source?: string
  message: string
}

interface LspDocumentSymbol {
  name: string
  detail?: string
  kind: number
  range: LspRange
  selectionRange: LspRange
  children?: LspDocumentSymbol[]
}

interface LspCompletionItem {
  label: string
  kind?: number
  detail?: string
  documentation?: string | { value: string }
}

interface LspTextEdit {
  range: LspRange
  newText: string
}

interface PendingRequest {
  resolve: (value: unknown) => void
  reject: (reason: Error) => void
  timer: ReturnType<typeof setTimeout>
}

interface DiagEntry {
  seq: number
  items: LspDiagnostic[]
}

interface DiagWaiter {
  minSeq: number
  resolve: (items: LspDiagnostic[]) => void
  timer: ReturnType<typeof setTimeout>
}

function isMarvFile(filePath: string): boolean {
  return filePath.toLowerCase().endsWith(".marv")
}

function normPath(filePath: string): string {
  return path.resolve(filePath)
}

function uriToNormPath(uri: string): string {
  if (uri.startsWith("file://")) {
    try {
      return normPath(fileURLToPath(uri))
    } catch {
      return normPath(decodeURIComponent(uri.slice("file://".length)))
    }
  }
  return normPath(uri)
}

function pathToUri(filePath: string): string {
  return pathToFileURL(normPath(filePath)).href
}

function relPath(rootDir: string, filePath: string): string {
  const rel = path.relative(rootDir, filePath)
  return rel && !rel.startsWith("..") && !path.isAbsolute(rel) ? rel : filePath
}

function formatLocation(rootDir: string, loc: LspLocation): string {
  const file = relPath(rootDir, uriToNormPath(loc.uri))
  const line = (loc.range?.start?.line ?? 0) + 1
  const col = (loc.range?.start?.character ?? 0) + 1
  return `${file}:${line}:${col}`
}

function formatDiagnostics(rootDir: string, filePath: string, items: readonly LspDiagnostic[]): string {
  const label = relPath(rootDir, filePath)
  if (items.length === 0) return `No diagnostics for ${label}.`
  const lines = [`Marvin LSP diagnostics for ${label}:`]
  for (const d of items) {
    const sev = SEVERITY_LABEL[d.severity ?? 1] ?? "error"
    const code = d.code !== undefined && d.code !== "" ? ` [${d.code}]` : ""
    const line = (d.range?.start?.line ?? 0) + 1
    const col = (d.range?.start?.character ?? 0) + 1
    lines.push(`- ${sev}${code} ${label}:${line}:${col}: ${d.message}`)
  }
  return lines.join("\n")
}

function formatSymbols(symbols: readonly LspDocumentSymbol[], indent = ""): string[] {
  const lines: string[] = []
  for (const sym of symbols) {
    const kind = SYMBOL_KIND_LABEL[sym.kind] ?? `kind(${sym.kind})`
    const line = (sym.selectionRange?.start?.line ?? sym.range?.start?.line ?? 0) + 1
    const col = (sym.selectionRange?.start?.character ?? sym.range?.start?.character ?? 0) + 1
    const detail = sym.detail ? ` — ${sym.detail}` : ""
    lines.push(`${indent}${kind} ${sym.name}${detail} (line ${line}:${col})`)
    if (sym.children && sym.children.length > 0) {
      lines.push(...formatSymbols(sym.children, `${indent}  `))
    }
  }
  return lines
}

function extractPatchTargets(patchText: string): { updated: string[]; deleted: string[] } {
  const updated: string[] = []
  const deleted: string[] = []
  let lastUpdated: string | undefined
  for (const rawLine of patchText.split(/\r?\n/)) {
    const addMatch = rawLine.match(/^\*\*\* Add File:\s*(.+)$/)
    if (addMatch) {
      const target = addMatch[1].trim()
      if (target) updated.push(target)
      lastUpdated = target
      continue
    }
    const updateMatch = rawLine.match(/^\*\*\* Update File:\s*(.+)$/)
    if (updateMatch) {
      const target = updateMatch[1].trim()
      if (target) updated.push(target)
      lastUpdated = target
      continue
    }
    const moveMatch = rawLine.match(/^\*\*\* Move to:\s*(.+)$/)
    if (moveMatch) {
      const target = moveMatch[1].trim()
      if (lastUpdated) {
        const idx = updated.lastIndexOf(lastUpdated)
        if (idx !== -1) updated.splice(idx, 1)
        deleted.push(lastUpdated)
      }
      if (target) updated.push(target)
      lastUpdated = target
      continue
    }
    const deleteMatch = rawLine.match(/^\*\*\* Delete File:\s*(.+)$/)
    if (deleteMatch) {
      const target = deleteMatch[1].trim()
      if (target) deleted.push(target)
      lastUpdated = undefined
    }
  }
  return { updated, deleted }
}

class MarvinLspClient {
  private readonly rootDir: string
  private readonly command: string
  private proc: ChildProcessWithoutNullStreams | null = null
  private initPromise: Promise<void> | null = null
  private nextId = 1
  private readBuf: Buffer = Buffer.alloc(0)
  private readonly pending = new Map<number, PendingRequest>()
  private readonly openDocs = new Map<string, number>()
  private readonly diagnostics = new Map<string, DiagEntry>()
  private readonly diagWaiters = new Map<string, DiagWaiter[]>()
  private diagSeq = 0
  private disposed = false

  constructor(rootDir: string, command = process.env.MARVIN || "marvin") {
    this.rootDir = normPath(rootDir)
    this.command = command
  }

  private async ensureStarted(): Promise<void> {
    if (this.disposed) throw new Error("Marvin LSP client has been shut down")
    if (this.initPromise) return this.initPromise

    this.initPromise = (async () => {
      const proc = spawn(this.command, ["lsp"], {
        cwd: this.rootDir,
        stdio: ["pipe", "pipe", "pipe"],
      })
      this.proc = proc
      this.readBuf = Buffer.alloc(0)

      const spawnError = new Promise<never>((_, reject) => {
        proc.once("error", (err) => {
          this.handleExit(err)
          reject(new Error(`Failed to start \`${this.command} lsp\`: ${err.message}`))
        })
      })

      proc.stdout.on("data", (chunk: Buffer) => this.onData(chunk))
      proc.stderr.resume()
      proc.once("exit", (code, signal) => {
        this.handleExit(new Error(`marvin lsp exited (code=${code}, signal=${signal})`))
      })

      const initReq = this.sendRequestRaw("initialize", {
        processId: process.pid,
        rootUri: pathToUri(this.rootDir),
        workspaceFolders: [{ name: path.basename(this.rootDir), uri: pathToUri(this.rootDir) }],
        capabilities: {
          textDocument: {
            synchronization: { didOpen: true, didChange: true, didSave: true },
            hover: { contentFormat: ["markdown", "plaintext"] },
            definition: {},
            references: {},
            documentSymbol: { hierarchicalDocumentSymbolSupport: true },
            completion: {},
            signatureHelp: {},
            formatting: {},
            publishDiagnostics: {},
          },
        },
      })

      await Promise.race([initReq, spawnError])
      this.sendNotificationRaw("initialized", {})
    })().catch((err) => {
      this.initPromise = null
      throw err
    })

    return this.initPromise
  }

  private handleExit(err: Error): void {
    this.proc = null
    this.initPromise = null
    this.openDocs.clear()
    this.readBuf = Buffer.alloc(0)
    for (const [id, req] of this.pending.entries()) {
      clearTimeout(req.timer)
      req.reject(err)
      this.pending.delete(id)
    }
    for (const [key, waiters] of this.diagWaiters.entries()) {
      for (const waiter of waiters) {
        clearTimeout(waiter.timer)
        waiter.resolve(this.diagnostics.get(key)?.items ?? [])
      }
      this.diagWaiters.delete(key)
    }
  }

  private sendFrame(payload: unknown): void {
    if (!this.proc || !this.proc.stdin.writable) {
      throw new Error("marvin lsp process is not running")
    }
    const body = Buffer.from(JSON.stringify(payload), "utf8")
    const header = Buffer.from(`Content-Length: ${body.length}\r\n\r\n`, "ascii")
    this.proc.stdin.write(Buffer.concat([header, body]))
  }

  private sendNotificationRaw(method: string, params: unknown): void {
    this.sendFrame({ jsonrpc: "2.0", method, params })
  }

  private sendRequestRaw(method: string, params: unknown, timeoutMs = REQUEST_TIMEOUT_MS): Promise<unknown> {
    const id = this.nextId++
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id)
        reject(new Error(`marvin lsp timed out waiting for ${method}`))
      }, timeoutMs)
      this.pending.set(id, { resolve, reject, timer })
      try {
        this.sendFrame({ jsonrpc: "2.0", id, method, params })
      } catch (err) {
        clearTimeout(timer)
        this.pending.delete(id)
        reject(err instanceof Error ? err : new Error(String(err)))
      }
    })
  }

  private onData(chunk: Buffer): void {
    this.readBuf = this.readBuf.length === 0 ? chunk : Buffer.concat([this.readBuf, chunk])
    while (true) {
      const headerEnd = this.readBuf.indexOf("\r\n\r\n")
      if (headerEnd === -1) return
      const headerText = this.readBuf.subarray(0, headerEnd).toString("ascii")
      const match = headerText.match(/content-length:\s*(\d+)/i)
      if (!match) {
        this.readBuf = this.readBuf.subarray(headerEnd + 4)
        continue
      }
      const contentLength = Number.parseInt(match[1], 10)
      const frameEnd = headerEnd + 4 + contentLength
      if (this.readBuf.length < frameEnd) return
      const bodyText = this.readBuf.subarray(headerEnd + 4, frameEnd).toString("utf8")
      this.readBuf = this.readBuf.subarray(frameEnd)
      try {
        this.handleMessage(JSON.parse(bodyText))
      } catch {
        // Ignore malformed JSON frames.
      }
    }
  }

  private handleMessage(msg: any): void {
    if (msg && typeof msg.id === "number" && this.pending.has(msg.id)) {
      const req = this.pending.get(msg.id)!
      this.pending.delete(msg.id)
      clearTimeout(req.timer)
      if (msg.error) {
        req.reject(new Error(`LSP error ${msg.error.code}: ${msg.error.message}`))
      } else {
        req.resolve(msg.result)
      }
      return
    }
    if (msg && msg.method === "textDocument/publishDiagnostics" && msg.params?.uri) {
      const filePath = uriToNormPath(String(msg.params.uri))
      const items: LspDiagnostic[] = Array.isArray(msg.params.diagnostics) ? msg.params.diagnostics : []
      const seq = ++this.diagSeq
      this.diagnostics.set(filePath, { seq, items })
      const waiters = this.diagWaiters.get(filePath)
      if (waiters && waiters.length > 0) {
        const remaining: DiagWaiter[] = []
        for (const waiter of waiters) {
          if (seq >= waiter.minSeq) {
            clearTimeout(waiter.timer)
            waiter.resolve(items)
          } else {
            remaining.push(waiter)
          }
        }
        if (remaining.length > 0) this.diagWaiters.set(filePath, remaining)
        else this.diagWaiters.delete(filePath)
      }
    }
  }

  private waitForDiagnostics(filePath: string, minSeq: number, timeoutMs = DIAGNOSTICS_WAIT_MS): Promise<LspDiagnostic[]> {
    const existing = this.diagnostics.get(filePath)
    if (existing && existing.seq >= minSeq) {
      return Promise.resolve(existing.items)
    }
    return new Promise((resolve) => {
      const timer = setTimeout(() => {
        const list = this.diagWaiters.get(filePath)
        if (list) {
          const next = list.filter((w) => w !== waiter)
          if (next.length > 0) this.diagWaiters.set(filePath, next)
          else this.diagWaiters.delete(filePath)
        }
        resolve(this.diagnostics.get(filePath)?.items ?? [])
      }, timeoutMs)
      const waiter: DiagWaiter = { minSeq, resolve, timer }
      const list = this.diagWaiters.get(filePath) ?? []
      list.push(waiter)
      this.diagWaiters.set(filePath, list)
    })
  }

  async syncFile(filePath: string, waitDiagnostics = true): Promise<LspDiagnostic[]> {
    await this.ensureStarted()
    const abs = normPath(filePath)
    const uri = pathToUri(abs)
    const text = await readFile(abs, "utf8")
    const nextSeq = this.diagSeq + 1
    const prevVersion = this.openDocs.get(abs)
    if (prevVersion === undefined) {
      this.openDocs.set(abs, 1)
      this.sendNotificationRaw("textDocument/didOpen", {
        textDocument: { uri, languageId: "marvin", version: 1, text },
      })
    } else {
      const version = prevVersion + 1
      this.openDocs.set(abs, version)
      this.sendNotificationRaw("textDocument/didChange", {
        textDocument: { uri, version },
        contentChanges: [{ text }],
      })
    }
    if (!waitDiagnostics) return this.diagnostics.get(abs)?.items ?? []
    return this.waitForDiagnostics(abs, nextSeq)
  }

  async closeFile(filePath: string): Promise<void> {
    const abs = normPath(filePath)
    if (!this.proc || !this.openDocs.has(abs)) return
    this.openDocs.delete(abs)
    this.diagnostics.delete(abs)
    try {
      this.sendNotificationRaw("textDocument/didClose", {
        textDocument: { uri: pathToUri(abs) },
      })
    } catch {
      // Ignore shutdown races.
    }
  }

  async request(method: string, filePath: string, params: Record<string, unknown> = {}): Promise<unknown> {
    await this.syncFile(filePath, false)
    return this.sendRequestRaw(method, {
      textDocument: { uri: pathToUri(filePath) },
      ...params,
    })
  }

  async dispose(): Promise<void> {
    this.disposed = true
    const proc = this.proc
    if (!proc) return
    try {
      await this.sendRequestRaw("shutdown", {}, SHUTDOWN_TIMEOUT_MS)
      this.sendNotificationRaw("exit", {})
    } catch {
      // Fall through to process termination.
    }
    if (!proc.killed) {
      proc.kill()
    }
    this.handleExit(new Error("marvin lsp disposed"))
  }
}

const MarvinLspInput = Schema.Struct({
  operation: Schema.Literals([
    "diagnostics",
    "hover",
    "definition",
    "references",
    "symbols",
    "completion",
    "signature",
    "format",
  ]).annotate({
    description:
      "LSP operation: diagnostics, hover, definition, references, symbols, completion, signature, or format",
  }),
  path: Schema.String.annotate({
    description: "Path to the .marv file (relative to workspace root or absolute)",
  }),
  line: Schema.optionalKey(Schema.Number).annotate({
    description: "1-based line number (required for hover, definition, references, completion, signature)",
  }),
  character: Schema.optionalKey(Schema.Number).annotate({
    description: "1-based column/character number (required for hover, definition, references, completion, signature)",
  }),
  includeDeclaration: Schema.optionalKey(Schema.Boolean).annotate({
    description: "Include the symbol declaration in references results (default: true)",
  }),
})

export default Plugin.define({
  id: "marvin-lsp",
  setup: async (ctx) => {
    const rootDir = ctx.location.directory
    const client = new MarvinLspClient(rootDir)

    const resolveMarvPath = (raw: string): string =>
      path.isAbsolute(raw) ? normPath(raw) : normPath(path.resolve(rootDir, raw))

    await ctx.tool.transform((tools) => {
      if (tools.get("marvin_lsp")) return
      tools.add({
        name: "marvin_lsp",
        description:
          "Query the Marvin Language Server (`marvin lsp`) for `.marv` files: diagnostics, hover types/signatures, go-to-definition, references, document symbols, completions, signature help, and formatting. Prefer this over grepping `.marv` files; `line` and `character` are 1-based.",
        input: MarvinLspInput,
        output: Schema.Unknown,
        execute: async (input) => {
          const abs = resolveMarvPath(input.path)
          const label = relPath(rootDir, abs)

          if (input.operation === "diagnostics") {
            const diags = await client.syncFile(abs, true)
            return {
              output: diags,
              content: formatDiagnostics(rootDir, abs, diags),
            }
          }

          if (input.operation === "symbols") {
            const res = (await client.request("textDocument/documentSymbol", abs)) as LspDocumentSymbol[] | null
            const list = Array.isArray(res) ? res : []
            const content =
              list.length > 0 ? `Symbols in ${label}:\n${formatSymbols(list).join("\n")}` : `No symbols in ${label}.`
            return { output: list, content }
          }

          if (input.operation === "format") {
            const edits = (await client.request("textDocument/formatting", abs, {
              options: { tabSize: 4, insertSpaces: true },
            })) as LspTextEdit[] | null
            const list = Array.isArray(edits) ? edits : []
            const content =
              list.length === 0
                ? `${label} is already formatted.`
                : `Formatted ${label} (${list.length} edit${list.length === 1 ? "" : "s"}):\n${list.map((e) => e.newText).join("\n")}`
            return { output: list, content }
          }

          if (input.line === undefined || input.character === undefined) {
            throw new Error(`\`line\` and \`character\` (1-based) are required for \`${input.operation}\`.`)
          }
          const position: LspPosition = {
            line: Math.max(0, Math.floor(input.line) - 1),
            character: Math.max(0, Math.floor(input.character) - 1),
          }

          if (input.operation === "hover") {
            const res = (await client.request("textDocument/hover", abs, { position })) as {
              contents?: string | { value?: string } | Array<string | { value?: string }>
            } | null
            if (!res || !res.contents) {
              return { output: null, content: `No hover information at ${label}:${input.line}:${input.character}.` }
            }
            const text =
              typeof res.contents === "string"
                ? res.contents
                : Array.isArray(res.contents)
                  ? res.contents.map((c) => (typeof c === "string" ? c : (c.value ?? ""))).join("\n")
                  : (res.contents.value ?? JSON.stringify(res.contents))
            return { output: res, content: text }
          }

          if (input.operation === "definition") {
            const res = (await client.request("textDocument/definition", abs, { position })) as
              | LspLocation
              | LspLocation[]
              | null
            const locs = !res ? [] : Array.isArray(res) ? res : [res]
            const content =
              locs.length === 0
                ? `No definition found at ${label}:${input.line}:${input.character}.`
                : locs.map((loc) => formatLocation(rootDir, loc)).join("\n")
            return { output: locs, content }
          }

          if (input.operation === "references") {
            const res = (await client.request("textDocument/references", abs, {
              position,
              context: { includeDeclaration: input.includeDeclaration ?? true },
            })) as LspLocation[] | null
            const locs = Array.isArray(res) ? res : []
            const content =
              locs.length === 0
                ? `No references found at ${label}:${input.line}:${input.character}.`
                : `References (${locs.length}):\n${locs.map((loc) => `- ${formatLocation(rootDir, loc)}`).join("\n")}`
            return { output: locs, content }
          }

          if (input.operation === "completion") {
            const res = (await client.request("textDocument/completion", abs, { position })) as
              | LspCompletionItem[]
              | { items?: LspCompletionItem[] }
              | null
            const items = Array.isArray(res) ? res : Array.isArray(res?.items) ? res.items : []
            const lines = items.slice(0, 50).map((it) => (it.detail ? `- ${it.label}: ${it.detail}` : `- ${it.label}`))
            const extra = items.length > 50 ? `\n... and ${items.length - 50} more` : ""
            const content =
              items.length === 0
                ? `No completions at ${label}:${input.line}:${input.character}.`
                : `Completions (${items.length}):\n${lines.join("\n")}${extra}`
            return { output: items, content }
          }

          const sig = (await client.request("textDocument/signatureHelp", abs, { position })) as {
            signatures?: Array<{ label: string; documentation?: string | { value: string } }>
            activeSignature?: number
            activeParameter?: number
          } | null
          if (!sig || !sig.signatures || sig.signatures.length === 0) {
            return { output: null, content: `No signature help at ${label}:${input.line}:${input.character}.` }
          }
          const activeSig = sig.signatures[sig.activeSignature ?? 0] ?? sig.signatures[0]
          const doc =
            typeof activeSig.documentation === "string"
              ? activeSig.documentation
              : (activeSig.documentation?.value ?? "")
          const header =
            sig.activeParameter !== undefined
              ? `${activeSig.label} (active parameter: ${sig.activeParameter})`
              : activeSig.label
          return { output: sig, content: doc ? `${header}\n${doc}` : header }
        },
      })
    })

    await ctx.tool.hook("execute.after", async (event) => {
      if (event.status !== "completed") return
      if (event.tool !== "edit" && event.tool !== "write" && event.tool !== "patch") return

      const updated: string[] = []
      const deleted: string[] = []
      if (event.tool === "edit" || event.tool === "write") {
        const rawPath = (event.input as { path?: unknown } | null)?.path
        if (typeof rawPath === "string" && rawPath.length > 0) {
          updated.push(rawPath)
        }
      } else if (event.tool === "patch") {
        const patchText = (event.input as { patchText?: unknown } | null)?.patchText
        if (typeof patchText === "string" && patchText.length > 0) {
          const parsed = extractPatchTargets(patchText)
          updated.push(...parsed.updated)
          deleted.push(...parsed.deleted)
        }
      }

      const marvDeleted = [...new Set(deleted.filter(isMarvFile).map(resolveMarvPath))]
      const marvUpdated = [...new Set(updated.filter(isMarvFile).map(resolveMarvPath))]
      if (marvDeleted.length === 0 && marvUpdated.length === 0) return

      for (const file of marvDeleted) {
        await client.closeFile(file).catch(() => {})
      }

      const blocks: string[] = []
      for (const file of marvUpdated) {
        try {
          const diags = await client.syncFile(file, true)
          if (diags.length > 0) {
            blocks.push(formatDiagnostics(rootDir, file, diags))
          }
        } catch {
          // Never fail a file edit if `marvin` is missing or cannot analyze the file.
        }
      }

      if (blocks.length === 0) return
      const summary = blocks.join("\n\n")
      const current = event.result.content
      if (typeof current === "string") {
        event.result = { ...event.result, content: `${current}\n\n${summary}` }
      } else if (Array.isArray(current)) {
        event.result = { ...event.result, content: [...current, { type: "text", text: summary }] }
      } else {
        event.result = { ...event.result, content: summary }
      }
    })

    return async () => {
      await client.dispose()
    }
  },
})
