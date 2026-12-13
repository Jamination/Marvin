-- Tests of editors/nvim, run by run.sh: nvim --headless -u NONE -l run.lua <repo root> <marvin> <scratch dir>
local root, marvin, tmp = arg[1], arg[2], arg[3]
vim.opt.rtp:prepend(root .. "/editors/nvim")
vim.cmd("filetype plugin indent on")
vim.cmd("syntax on")
require("marvin").setup({ marvin = marvin })
-- ftdetect/ is not sourced after startup under -u NONE
vim.cmd("runtime! ftdetect/marvin.lua")
local failed = false
local function fail(msg)
  failed = true
  print("FAIL " .. msg)
end

-- 1. Syntax: the group at the first occurrence of a piece of text
local syn = tmp .. "/syn.marv"
vim.fn.writefile({
  "fn main() { // hi TODO",
  "    c := '\\n'",
  '    s := `raw \\ "x`',
  "    x := a / b -> 0x1F @lbl",
  "    // marvin fmt: off",
  '    t := "a // b"',
  "    p := Point{x: 1}",
  "}",
}, syn)
vim.cmd("edit " .. syn)
for _, t in ipairs({
  { 1, "//", "marvinComment" }, { 1, "TODO", "marvinTodo" }, { 1, "main", "marvinFuncDecl" }, { 1, "fn", "marvinKeyword" },
  { 2, "'", "marvinChar" }, { 3, "raw", "marvinRawString" }, { 3, '"x', "marvinRawString" },
  { 4, "/", "marvinOperator" }, { 4, "->", "marvinOperator" }, { 4, "0x", "marvinNumber" }, { 4, "@", "marvinLabel" },
  { 5, "//", "marvinFmtDirective" }, { 6, "//", "marvinString" }, { 7, "Point", "marvinCamelType" },
}) do
  local col = vim.fn.getline(t[1]):find(t[2], 1, true)
  local got = vim.fn.synIDattr(vim.fn.synID(t[1], col, 1), "name")
  if got ~= t[3] then
    fail(string.format("syntax: line %d `%s` is %s, expected %s", t[1], t[2], got, t[3]))
  end
end
vim.cmd("bwipeout!")

-- 2. Indentation: marvin fmt laid out src/ and std/, so no line may move. The one layout that
-- is not reproduced: the patterns of a match arm wrapped after a comma (2 lines, src/debug.marv)
local allowed, lines, bad = 2, 0, 0
for _, dir in ipairs({ "src", "std" }) do
  for _, f in ipairs(vim.fn.glob(root .. "/" .. dir .. "/*.marv", false, true)) do
    vim.cmd("silent edit " .. vim.fn.fnameescape(f))
    for l = 1, vim.fn.line("$") do
      if vim.fn.getline(l):match("%S") then
        lines = lines + 1
        local want, got = vim.fn.indent(l), _G.marvin_indent_expr(l)
        if got ~= -1 and got ~= want then
          bad = bad + 1
          print(string.format("%s:%d: indented to %d, marvin fmt has %d", f, l, got, want))
        end
      end
    end
    vim.cmd("silent bwipeout!")
  end
end
print(string.format("indent: %d lines, %d differ from marvin fmt (%d allowed)", lines, bad, allowed))
if bad > allowed then
  fail("indent")
end

-- 3. LSP, :MarvinFmt and :MarvinCheck
local main = tmp .. "/main.marv"
vim.fn.writefile({
  "fn add(a: i64, b: i64) -> i64 {", "return a+b", "}", "",
  "fn main() {", "    print(add(1, 2), undefined_thing)", "}",
}, main)
vim.cmd("edit " .. main)
if vim.bo.filetype ~= "marvin" or vim.bo.indentexpr == "" or not vim.bo.makeprg:find("check") then
  fail("filetype: ft=" .. vim.bo.filetype .. " indentexpr=" .. vim.bo.indentexpr .. " makeprg=" .. vim.bo.makeprg)
end
if not vim.wait(10000, function() return #vim.lsp.get_clients({ bufnr = 0, name = "marvin" }) > 0 end) then
  fail("lsp: marvin lsp did not attach")
else
  local client = vim.lsp.get_clients({ bufnr = 0, name = "marvin" })[1]
  vim.wait(5000, function() return #vim.diagnostic.get(0) > 0 end)
  local d = vim.diagnostic.get(0)[1]
  if not d or not d.message:find("undefined_thing", 1, true) then
    fail("lsp: no diagnostic for the unknown identifier")
  end
  local pos = { textDocument = { uri = vim.uri_from_bufnr(0) }, position = { line = 5, character = 11 } }
  local hover = vim.inspect((client:request_sync("textDocument/hover", pos, 5000, 0) or {}).result)
  if not hover:find("fn add(a: i64, b: i64) -> i64", 1, true) then
    fail("lsp: hover is " .. hover)
  end
  local def = (client:request_sync("textDocument/definition", pos, 5000, 0) or {}).result
  if not def or (def.range or def[1].range).start.line ~= 0 then
    fail("lsp: definition is " .. vim.inspect(def))
  end
end
vim.cmd("MarvinFmt")
if vim.fn.getline(2) ~= "    return a + b" then
  fail(":MarvinFmt left `" .. vim.fn.getline(2) .. "`")
end
vim.cmd("MarvinCheck")
local qf = vim.fn.getqflist()
if #qf ~= 1 or qf[1].lnum ~= 6 then
  fail(":MarvinCheck quickfix is " .. vim.inspect(qf))
end
print("syntax, lsp, fmt and check: " .. (failed and "FAILED" or "ok"))
vim.cmd("silent! bwipeout!")

-- 4. Declarations: motions, text objects, outline, the name around the cursor, %
local nav = require("marvin.nav")
local function eq(what, got, want)
  if not vim.deep_equal(got, want) then
    fail(string.format("%s: got %s, expected %s", what, vim.inspect(got), vim.inspect(want)))
  end
end
local source = {
  "use std.math",
  "",
  "// The size of a tile, in pixels.",
  "// (two lines of documentation)",
  "const TILE: f32 = 16.0",
  "priv const NAMES = [3]str{",
  '    "a{",',
  '    "b",   // a brace in a comment: {',
  '    "c",',
  "}",
  "",
  "counter: i64",
  "priv total := 0",
  "",
  "struct Game {",
  "    score: i64",
  "    name: str",
  "}",
  "",
  "enum Kind {",
  "    Small,",
  "    Large,",
  "}",
  "",
  "// A raw string with brackets, a quote and a line that looks like a declaration.",
  "const SHADER = `",
  "fn not_a_declaration() {",
  '    path = "C:\\dir\\',
  "`",
  "",
  "const EMPTY = ``",
  "",
  "priv inline fn brace(c: u8) -> bool {",
  "    // it's `{` or `}`: don't count these { { {",
  "    return c == '{' || c == '}' || c == '\"' || c == '`' || c == '\\''",
  "}",
  "",
  'extern "libc.so.6" fn getpid() -> i32',
  "extern LIBC errno: i32",
  "",
  "fn step(g: *Game,",
  "    dt: f32) -> f32 {",
  "    total := g.score +",
  "        1",
  "    for i in 0..3 {",
  "        @outer loop {",
  "            if brace(NAMES[i][0]) {",
  "                break @outer",
  "            }",
  "        }",
  "    }",
  "    return f32(total) * dt",
  "}",
  "",
  "when TARGET_OS == Linux {",
  '    const SEP = "/"',
  "",
  "    // Opens the thing.",
  "    priv fn open_it(name: str) -> bool {",
  "        return len(name) > 0",
  "    }",
  "} else {",
  '    const SEP = "\\\\"',
  "}",
  "",
  'test "step adds one" {',
  "    g := Game{score: 1}",
  "    assert step(&g, 1.0) == 2.0",
  "}",
}
local navf = tmp .. "/nav.marv"
vim.fn.writefile(source, navf)
vim.lsp.enable("marvin", false)
vim.cmd("edit " .. navf)
local function at(text, off)
  for l, line in ipairs(source) do
    local c = line:find(text, 1, true)
    if c then
      vim.api.nvim_win_set_cursor(0, { l, c - 1 + (off or 0) })
      return
    end
  end
  fail("no `" .. text .. "` in the source")
end
local function line()
  return vim.fn.getline(".")
end
local listed = {}
for _, d in ipairs(nav.decls(0)) do
  listed[#listed + 1] = d.kind .. " " .. d.name .. " " .. (d.stop - d.start + 1)
end
eq("declarations", listed, {
  "const TILE 1", "const NAMES 5", "var counter 1", "var total 1", "struct Game 4", "enum Kind 4",
  "const SHADER 4", "const EMPTY 1", "fn brace 4", "fn getpid 1", "var errno 1", "fn step 13",
  "const SEP 1", "fn open_it 3", "const SEP 1", "test step adds one 4",
})
-- [[ from inside a function, then back over every declaration before it
at("break @outer")
local visited = {}
for _ = 1, 13 do
  vim.cmd("normal [[")
  visited[#visited + 1] = line()
end
eq("[[", visited, {
  "fn step(g: *Game,", "extern LIBC errno: i32", 'extern "libc.so.6" fn getpid() -> i32',
  "priv inline fn brace(c: u8) -> bool {", "const EMPTY = ``", "const SHADER = `", "enum Kind {", "struct Game {",
  "priv total := 0", "counter: i64", "priv const NAMES = [3]str{", "const TILE: f32 = 16.0", "use std.math",
})
at("break @outer")
vim.cmd("normal ]]")
eq("]] into a when", line(), '    const SEP = "/"')
eq("]] column", vim.fn.col("."), 5)
vim.cmd("normal ]]")
eq("]] again", line(), "    priv fn open_it(name: str) -> bool {")
at("break @outer")
vim.cmd("normal 3]]")
eq("3]]", line(), '    const SEP = "\\\\"')
at("assert step")
vim.cmd("normal ]]")
eq("]] after the last one", vim.fn.line("."), #source)
at("break @outer")
vim.cmd("normal ][")
eq("][", { vim.fn.line("."), line() }, { 53, "}" })
vim.cmd("normal ][")
eq("][ again", line(), '    const SEP = "/"')
at("break @outer")
vim.cmd("normal []")
eq("[]", line(), "extern LIBC errno: i32")
at("const SHADER")
vim.cmd("normal ][")
eq("][ over a raw string", vim.fn.line("."), 29)
at("name: str")
vim.cmd("normal [[")
eq("[[ in a struct", line(), "struct Game {")
-- as motions of an operator, and the text objects
at("break @outer")
vim.cmd("normal yaf")
eq("yaf", vim.fn.getreg('"'), table.concat(vim.list_slice(source, 41, 53), "\n") .. "\n")
vim.cmd("normal yif")
eq("yif", vim.fn.getreg('"'), table.concat(vim.list_slice(source, 42, 52), "\n") .. "\n")
at("const TILE", 3)
vim.cmd("normal yaf")
eq("yaf with documentation", vim.fn.getreg('"'), table.concat(vim.list_slice(source, 3, 5), "\n") .. "\n")
at("// Opens the thing")
vim.cmd("normal vafy")
eq("vaf from the documentation", vim.fn.getreg('"'), table.concat(vim.list_slice(source, 58, 61), "\n") .. "\n")
at("Small,")
vim.cmd("normal yif")
eq("yif in an enum", vim.fn.getreg('"'), "    Small,\n    Large,\n")
at("return c ==")
vim.cmd("normal y]]")
eq("y]]", vim.fn.getreg('"'):sub(-3), "}\n\n")
-- the name around the cursor
local names = {}
for _, t in ipairs({ "break @outer", "return len(name)", "name: str", "assert step", "when TARGET_OS", "use std.math" }) do
  at(t)
  names[#names + 1] = require("marvin").current_decl()
end
eq("current_decl", names, { "step", "open_it", "Game", "step adds one", "", "" })
-- :MarvinOutline
vim.cmd("MarvinOutline")
vim.cmd("lclose")
local ll = vim.fn.getloclist(0)
eq("outline", { #ll, ll[9].lnum, vim.trim(ll[9].text) }, { 16, 33, "fn     brace" })
-- % skips the brackets of the comment and of the character literals
vim.cmd("packadd matchit")
vim.cmd("runtime plugin/matchit.vim")
at("priv inline fn brace")
vim.cmd("normal $%")
eq("% over the body of brace", vim.fn.line("."), 36)
vim.cmd("normal %")
eq("% back", vim.fn.line("."), 33)
-- a `//` comment continues on the next line
at("// Opens the thing")
vim.cmd("normal omore\27")
eq("comment leader", line(), "    // more")
vim.cmd("silent undo")

-- 5. The declarations of src/ and std/ against the language server's document symbols: the
-- same names on the same lines, and the same last line for every function (it has the
-- extent of nothing else); the server does not list what is inside a top-level `when`
local ndecls, nfiles = 0, 0
for _, dir in ipairs({ "src", "std" }) do
  for _, f in ipairs(vim.fn.glob(root .. "/" .. dir .. "/*.marv", false, true)) do
    local syms = vim.json.decode(vim.system({ marvin, "query", "symbols", f }, { text = true }):wait().stdout)
    local decls = nav.scan_lines(vim.fn.readfile(f))
    local mine = {}
    for _, d in ipairs(decls) do
      mine[d.start] = d
    end
    nfiles, ndecls = nfiles + 1, ndecls + #decls
    local known = 0
    for _, s in ipairs(syms) do
      local l1, l2 = s.range.start.line + 1, s.range["end"].line + 1
      local d = mine[l1]
      if not d or d.name ~= s.name or (l2 > l1 and d.stop ~= l2) then
        fail(string.format("%s:%d: the server has %s (to line %d), the plugin %s", f, l1, s.name, l2, vim.inspect(d)))
      else
        known = known + 1
      end
    end
    for _, d in ipairs(decls) do
      if vim.fn.readfile(f)[d.start]:match("^%S") then
        known = known - 1
      end
    end
    if known ~= 0 then
      fail(string.format("%s: %d declarations at column 1 that the server does not list", f, -known))
    end
  end
end
print(string.format("declarations: %d in %d files of src/ and std/", ndecls, nfiles))
if ndecls < 10000 then
  fail("declarations: too few")
end

-- 6. Go to definition: by a search of the sources without a server, then through `marvin lsp`
-- in a program of several files, into the library, and in a file with a syntax error
local function write(dir)
  vim.fn.mkdir(dir .. "/parts", "p")
  vim.fn.writefile({
    "use std.crypto", 'use "types.marv"', 'use "parts/sim.marv"', "",
    "fn main() {", "    g := Game{score: 1}", "    h := sha256_new()", "    print(step(&g), h.buf_len)", "}",
  }, dir .. "/main.marv")
  vim.fn.writefile({
    "struct Game {", "    score: i64", "}", "",
    "// One more point.", "fn bonus(g: *Game) -> i64 {", "    return g.score + 1", "}",
  }, dir .. "/types.marv")
  -- includes nothing: its names come from the program main.marv is
  vim.fn.writefile({
    "fn step(g: *Game) -> i64 {", "    extra := abs(-1)", "    h := sha256_new()",
    "    return bonus(g) + extra + h.buf_len", "}",
  }, dir .. "/parts/sim.marv")
end
local function goto_def(text)
  local l = vim.fn.search("\\V" .. text, "cw")
  if l == 0 then
    fail("no `" .. text .. "`")
    return {}
  end
  local back = vim.api.nvim_get_current_buf()
  vim.cmd("normal gd")
  local res = { vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t"), line() }
  local path = vim.api.nvim_buf_get_name(0)
  vim.api.nvim_set_current_buf(back)
  return res, path
end
local sdir = tmp .. "/search"
write(sdir)
vim.cmd("edit " .. sdir .. "/parts/sim.marv")
eq("no client", #vim.lsp.get_clients({ bufnr = 0 }), 0)
eq("search: a local", goto_def("extra + h"), { "sim.marv", "    extra := abs(-1)" })
eq("search: a parameter", goto_def("g) + extra"), { "sim.marv", "fn step(g: *Game) -> i64 {" })
eq("search: another file", goto_def("bonus(g)"), { "types.marv", "fn bonus(g: *Game) -> i64 {" })
eq("search: a type", goto_def("Game) -> i64"), { "types.marv", "struct Game {" })
eq("search: not in the project", goto_def("sha256_new"), { "sim.marv", "    h := sha256_new()" })

-- (a copy of the compiler with no checkout around it: the library comes from the cache)
local bin = tmp .. "/away/bin/marvin"
vim.fn.mkdir(tmp .. "/away/bin", "p")
vim.uv.fs_copyfile(marvin, bin)
vim.uv.fs_chmod(bin, 493)
vim.env.XDG_CACHE_HOME = tmp .. "/cache"
require("marvin").setup({ marvin = bin })
local ldir = tmp .. "/lsp"
write(ldir)
vim.cmd("edit " .. ldir .. "/parts/sim.marv")
if not vim.wait(10000, function() return #vim.lsp.get_clients({ bufnr = 0, name = "marvin" }) > 0 end) then
  fail("lsp: marvin lsp did not attach to parts/sim.marv")
else
  vim.wait(1500, function() return #vim.diagnostic.get(0) > 0 end)
  eq("lsp: diagnostics of a file of a program", #vim.diagnostic.get(0), 0)
  eq("lsp: another file", goto_def("bonus(g)"), { "types.marv", "fn bonus(g: *Game) -> i64 {" })
  eq("lsp: a type", goto_def("Game) -> i64"), { "types.marv", "struct Game {" })
  eq("lsp: a local", goto_def("extra + h"), { "sim.marv", "    extra := abs(-1)" })
  local res, path = goto_def("sha256_new")
  eq("lsp: the library", res, { "crypto.marv", "fn sha256_new() -> Sha256 {" })
  if not (path or ""):find(tmp .. "/cache/marvin/lib-", 1, true) then
    fail("lsp: the library file is " .. tostring(path))
  end
  eq("lsp: the prelude", (goto_def("abs(-1)"))[1], "prelude.marv")
  -- a syntax error: the server has no answer, the search of the sources does
  vim.api.nvim_buf_set_lines(0, -1, -1, false, { "fn broken( {" })
  vim.wait(1500, function() return #vim.diagnostic.get(0) > 0 end)
  eq("lsp: with a syntax error", goto_def("bonus(g)"), { "types.marv", "fn bonus(g: *Game) -> i64 {" })
  vim.cmd("silent undo")
end
print("declarations and definitions: " .. (failed and "FAILED" or "ok"))
vim.bo.modified = false
vim.cmd(failed and "cquit!" or "qall!")
