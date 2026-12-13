-- Marvin for Neovim: the declarations of a buffer (motions, text objects, outline, the name of
-- the one around the cursor) and go to definition with a search of the sources behind the
-- language server.
--
-- The top-level forms (src/parser.marv, `decl`): `fn`, `struct`, `enum`, `const`, a variable
-- (`name: T`, `name := value`), `test "name"`, `use`, `when`; `priv`, `inline` / `noinline` and
-- `extern LIB` stand in front. The ones with a name are the declarations here; those inside a
-- top-level `when` count too.
local M = {}

local CONTINUES = {}
for c in ("+-*/%^&|=<>,."):gmatch(".") do
  CONTINUES[c] = true
end
local OPEN = { ["("] = true, ["["] = true, ["{"] = true }
local CLOSE = { [")"] = true, ["]"] = true, ["}"] = true }

-- (kind, name, column of the name from 0) if `line` starts a declaration when it is at top level
local function parse_decl(line)
  local indent, rest = line:match("^(%s*)(.*)$")
  local col = #indent
  local function skip(pat)
    local s = rest:match(pat)
    if s then
      col = col + #s
      rest = rest:sub(#s + 1)
      return true
    end
  end
  skip("^priv%s+")
  if not skip("^inline%s+") then
    skip("^noinline%s+")
  end
  if not skip('^extern%s+"[^"]*"%s+') then
    skip("^extern%s+[%a_][%w_]*%s+")
  end
  local kw, gap, name = rest:match("^(%l+)(%s+)([%a_][%w_]*)")
  if kw == "fn" or kw == "struct" or kw == "enum" or kw == "const" then
    return kw, name, col + #kw + #gap
  end
  local tgap, tname = rest:match('^test(%s+)"([^"]*)"')
  if tname then
    return "test", tname, col + 4 + #tgap + 1
  end
  name = rest:match("^([%a_][%w_]*)%s*:")
  if name then
    return "var", name, col
  end
end

-- does the `{` on this line open a branch of a `when`?
local function when_line(line)
  local t = line:match("^%s*(.*)$")
  return t:match("^when%f[^%w_]") ~= nil or t:match("^}%s*else%s+when%f[^%w_]") ~= nil or t:match("^}%s*else%s*{") ~= nil
end

-- The declarations of `lines`, in order: { kind, name, col, start, stop } (lines from 1), and
-- for every line whether it lies in code (not inside a raw string that began above it).
function M.scan_lines(lines)
  local stack = {} -- one entry per open bracket: true for the brace of a top-level `when`
  local in_raw = false
  local recs = {}
  for i, line in ipairs(lines) do
    local top = not in_raw
    if top then
      for _, w in ipairs(stack) do
        if not w then
          top = false
          break
        end
      end
    end
    local rec = { top = top, depth = #stack, raw = in_raw }
    local is_when
    local j, n, last = 1, #line, nil
    while j <= n do
      local c = line:sub(j, j)
      if in_raw then
        local e = line:find("`", j, true)
        if not e then
          break
        end
        in_raw, last, j = false, "`", e + 1
      elseif c == "/" and line:sub(j + 1, j + 1) == "/" then
        break
      elseif c == '"' then
        j = j + 1
        while j <= n and line:sub(j, j) ~= '"' do
          j = j + (line:sub(j, j) == "\\" and 2 or 1)
        end
        last, j = '"', j + 1
      elseif c == "'" then
        if line:sub(j + 1, j + 1) == "\\" then
          local e = line:find("'", j + 3, true)
          j = (e or j) + 1
        elseif line:sub(j + 2, j + 2) == "'" then
          j = j + 3
        else
          -- (a character of several bytes)
          local e = line:find("'", j + 1, true)
          j = (e and e - j <= 5 and e or j) + 1
        end
        last = "'"
      elseif c == "`" then
        in_raw, j = true, j + 1
      elseif OPEN[c] then
        local w = false
        if c == "{" then
          if is_when == nil then
            is_when = when_line(line)
          end
          w = is_when
          for _, outer in ipairs(stack) do
            w = w and outer
          end
        end
        stack[#stack + 1] = w
        last, j = c, j + 1
      elseif CLOSE[c] then
        stack[#stack] = nil
        last, j = c, j + 1
      else
        if not c:match("%s") then
          last = c
        end
        j = j + 1
      end
    end
    rec.depth_end, rec.raw_end, rec.last = #stack, in_raw, last
    recs[i] = rec
  end
  local decls = {}
  for i, line in ipairs(lines) do
    if recs[i].top then
      local kind, name, col = parse_decl(line)
      if kind then
        -- its end: the first line after which no bracket or raw string of it is open and
        -- which does not end in an operator
        local k = i
        while k < #lines do
          local r = recs[k]
          if r.raw_end or r.depth_end > recs[i].depth or (r.last and CONTINUES[r.last]) then
            k = k + 1
          else
            break
          end
        end
        decls[#decls + 1] = { kind = kind, name = name, col = col, start = i, stop = k }
      end
    end
  end
  return decls, recs
end

local cache = {}

-- the declarations of a buffer (scanned again when it changed)
function M.decls(bufnr)
  bufnr = (bufnr == nil or bufnr == 0) and vim.api.nvim_get_current_buf() or bufnr
  local tick = vim.api.nvim_buf_get_changedtick(bufnr)
  local c = cache[bufnr]
  if not c or c.tick ~= tick then
    local decls, recs = M.scan_lines(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
    c = { tick = tick, decls = decls, recs = recs }
    cache[bufnr] = c
    vim.api.nvim_buf_attach(bufnr, false, {
      on_detach = function()
        cache[bufnr] = nil
      end,
    })
  end
  return c.decls, c.recs
end

-- the innermost declaration that line `lnum` (default: the cursor's) is in, or nil
function M.decl_at(bufnr, lnum)
  lnum = lnum or vim.api.nvim_win_get_cursor(0)[1]
  local found
  for _, d in ipairs(M.decls(bufnr)) do
    if d.start > lnum then
      break
    end
    if lnum <= d.stop then
      found = d
    end
  end
  return found
end

-- The name of the declaration around the cursor, "" between declarations: for a statusline,
-- %{v:lua.require'marvin'.current_decl()}
function M.current_decl()
  local d = M.decl_at(0)
  return d and d.name or ""
end

local function jump(lnum)
  vim.cmd("normal! m'")
  local line = vim.fn.getline(lnum)
  vim.api.nvim_win_set_cursor(0, { lnum, #line:match("^%s*") })
end

-- `[[` / `]]`: to the start of the count-th declaration before / after the cursor's line;
-- `[]` / `][`: to the end of one. `forward`, `to_end`: which of the four.
function M.goto_decl(forward, to_end)
  local decls = M.decls(0)
  local cur = vim.api.nvim_win_get_cursor(0)[1]
  local lines = {}
  for _, d in ipairs(decls) do
    lines[#lines + 1] = to_end and d.stop or d.start
  end
  table.sort(lines)
  local target
  for _ = 1, vim.v.count1 do
    local nxt
    if forward then
      for _, l in ipairs(lines) do
        if l > (target or cur) then
          nxt = l
          break
        end
      end
    else
      for k = #lines, 1, -1 do
        if lines[k] < (target or cur) then
          nxt = lines[k]
          break
        end
      end
    end
    if not nxt then
      break
    end
    target = nxt
  end
  if target then
    jump(target)
  elseif #decls == 0 or (forward and cur >= lines[#lines]) or (not forward and cur <= lines[1]) then
    -- none in that direction: the end or the beginning of the buffer, as `]]` and `[[` do
    jump(forward and vim.fn.line("$") or 1)
  end
end

-- The lines of the text object of the declaration around the cursor (or the next one):
-- `around` with the comment lines directly above it, else its body (the lines between its
-- brackets; the whole declaration if it has none).
function M.object_range(around)
  local cur = vim.api.nvim_win_get_cursor(0)[1]
  local d = M.decl_at(0, cur)
  if not d then
    -- in the documentation above a declaration, or before one
    for _, x in ipairs(M.decls(0)) do
      if x.start > cur then
        d = x
        break
      end
    end
  end
  if not d then
    return nil
  end
  local first, last = d.start, d.stop
  if around then
    while first > 1 and vim.fn.getline(first - 1):match("^%s*//") do
      first = first - 1
    end
  elseif last > first + 1 and vim.fn.getline(last):match("^%s*[%]})]") then
    first, last = first + 1, last - 1
  end
  return first, last
end

function M.select_object(around)
  local first, last = M.object_range(around)
  if first then
    vim.cmd(string.format("normal! %dGV%dG", first, last))
  end
end

-- :MarvinOutline: the declarations of the buffer in the location list
function M.outline()
  local buf = vim.api.nvim_get_current_buf()
  local items = {}
  for _, d in ipairs(M.decls(buf)) do
    items[#items + 1] = {
      bufnr = buf,
      lnum = d.start,
      col = d.col + 1,
      text = string.format("%-6s %s", d.kind, d.name),
    }
  end
  vim.fn.setloclist(0, {}, " ", { title = "Marvin declarations", items = items })
  if #items > 0 then
    vim.cmd("lopen")
  else
    vim.notify("marvin: no declarations", vim.log.levels.INFO)
  end
end

-- ---------- go to definition ----------

-- the Marvin files to search: those of the buffer's directory, then those of its project
-- (`root_markers`); without a project, those of the two directories above
local function project_files(file, root_markers)
  local dir = vim.fs.dirname(file)
  local out, seen = {}, {}
  local function add(list)
    for _, f in ipairs(list) do
      f = vim.fs.normalize(f)
      if not seen[f] then
        seen[f] = true
        out[#out + 1] = f
      end
    end
  end
  add(vim.fn.glob(dir .. "/*.marv", false, true))
  local root = vim.fs.root(file, root_markers)
  if root then
    local all = vim.fn.globpath(root, "**/*.marv", false, true)
    if #all <= 4000 then
      add(all)
    end
  else
    local up = vim.fs.dirname(dir)
    add(vim.fn.glob(up .. "/*.marv", false, true))
    add(vim.fn.glob(vim.fs.dirname(up) .. "/*.marv", false, true))
  end
  return out
end

-- the local `name` of the declaration around line `lnum`: the first `name:` or `name :=` in it
-- before that line's end (a parameter or a variable)
local function local_definition(lines, decls, lnum, name)
  local d
  for _, x in ipairs(decls) do
    if x.start <= lnum and lnum <= x.stop then
      d = x
    end
  end
  if not d then
    return nil
  end
  local pat = "%f[%w_]" .. name .. "%f[^%w_]%s*:"
  for l = d.start, lnum do
    local code = lines[l]:gsub("//.*$", "")
    local s = code:find(pat)
    if s and not (l == d.start and d.name == name and s - 1 == d.col) then
      return { lnum = l, col = s - 1 }
    end
  end
end

-- The declarations of `name`, found by searching the sources: { filename, lnum, col (from 0) }.
-- For the buffer `bufnr` with the cursor on line `lnum`.
function M.search_definitions(name, bufnr, lnum, root_markers)
  bufnr = (bufnr == nil or bufnr == 0) and vim.api.nvim_get_current_buf() or bufnr
  local here = vim.fs.normalize(vim.api.nvim_buf_get_name(bufnr))
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local decls = M.decls(bufnr)
  local out = {}
  if lnum then
    local loc = local_definition(lines, decls, lnum, name)
    if loc then
      return { { filename = here, lnum = loc.lnum, col = loc.col } }
    end
  end
  for _, d in ipairs(decls) do
    if d.name == name and d.kind ~= "test" then
      out[#out + 1] = { filename = here, lnum = d.start, col = d.col }
    end
  end
  if here == "" then
    return out
  end
  for _, f in ipairs(project_files(here, root_markers or { ".git" })) do
    if f ~= here then
      local b = vim.fn.bufnr(f)
      local flines
      if b ~= -1 and vim.api.nvim_buf_is_loaded(b) then
        flines = vim.api.nvim_buf_get_lines(b, 0, -1, false)
      else
        local ok, read = pcall(vim.fn.readfile, f)
        flines = ok and read or {}
      end
      if table.concat(flines, "\n"):find(name, 1, true) then
        for _, d in ipairs(M.scan_lines(flines)) do
          if d.name == name and d.kind ~= "test" then
            out[#out + 1] = { filename = f, lnum = d.start, col = d.col }
          end
        end
      end
    end
  end
  return out
end

-- 'tagfunc': CTRL-], :tag and the `gd` of the plugin. The language server is asked first;
-- where it has no answer (no server, a file it cannot analyse because of a syntax error),
-- the declaration is searched for by name.
function M.tagfunc(pattern, flags)
  if flags:find("i", 1, true) then
    return vim.NIL
  end
  if #vim.lsp.get_clients({ bufnr = 0, name = "marvin" }) > 0 then
    local ok, tags = pcall(vim.lsp.tagfunc, pattern, flags)
    if ok and type(tags) == "table" and #tags > 0 then
      return tags
    end
  end
  local name = pattern:match("[%a_][%w_]*")
  if not name then
    return vim.NIL
  end
  local at_cursor = flags:find("c", 1, true) ~= nil
  local lnum = at_cursor and vim.api.nvim_win_get_cursor(0)[1] or nil
  local tags = {}
  for _, loc in ipairs(M.search_definitions(name, 0, lnum, require("marvin").config.root_markers)) do
    tags[#tags + 1] = {
      name = pattern,
      filename = loc.filename,
      cmd = string.format("call cursor(%d, %d)", loc.lnum, loc.col + 1),
    }
  end
  return #tags > 0 and tags or vim.NIL
end

return M
