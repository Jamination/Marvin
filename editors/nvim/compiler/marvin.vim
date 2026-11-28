" Compiler plugin for Marvin (`marvin`)
if exists("current_compiler")
  finish
endif
let current_compiler = "marvin"

let s:marvin = get(g:, "marvin_marvin_command", "marvin")
execute "CompilerSet makeprg=" . escape(s:marvin . " check -W %:S", ' \|"')
CompilerSet errorformat=%f:%l:%c:\ %trror:\ %m,%f:%l:%c:\ %tarning:\ %m,%-G%.%#
