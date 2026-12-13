" Syntax highlighting for Marvin (Marvin)
if exists("b:current_syntax")
  finish
endif

syn case match

" Operators
syn match marvinOperator ":=\|->\|=>\|\.\.=\|\.\.\|&&\|||\|==\|!=\|<=\|>=\|<<\|>>\|[-+*/%&|^!~<>?=]"

" Numbers
syn match marvinNumber "\<\(0[xX][0-9A-Fa-f_]\+\|0[bB][01_]\+\|0[oO][0-7_]\+\|[0-9][0-9_]*\(\.[0-9_]\+\)\?\([eE][+-]\?[0-9_]\+\)\?\)\>"

" Loop labels
syn match marvinLabel "@[A-Za-z_][A-Za-z0-9_]*"

" Keywords
syn keyword marvinKeyword fn struct enum const priv use when extern inline noinline test defer assert
syn keyword marvinConditional if else match
syn keyword marvinRepeat for in by while loop break continue
syn keyword marvinStatement return

" Built-in constants & booleans
syn keyword marvinBoolean true false
syn keyword marvinConstant nil Some None TARGET_OS TARGET_ARCH Linux Windows MacOS X86_64 Arm64

" Primitive, math & core generic types
syn keyword marvinType i8 i16 i32 i64 u8 u16 u32 u64 f32 f64 bool str never
syn keyword marvinType vec2 vec3 vec4 quat mat4 Opt Vec Map Region

" Built-in & prelude functions
syn keyword marvinBuiltin print put putf eprint eput flush fmt fmtf fmti hex to_base
syn keyword marvinBuiltin len sizeof offsetof variant_count std140_size std430_size hlsl_cbuffer_size
syn keyword marvinBuiltin cast ptr mkslice memcopy memfill copy fill hash clone panic embed exit args env_get
syn keyword marvinBuiltin alloc new vec vec_of vec_fill map mark release region enter leave reset region_free mem_used
syn keyword marvinBuiltin sort sort_by min max abs floor ceil swap reverse sqrt fabs fmin fmax
syn keyword marvinBuiltin popcnt ctz clz bswap rotl rotr mulhi sat_add sat_sub syscall
syn keyword marvinBuiltin atomic_load atomic_store atomic_swap atomic_add atomic_sub
syn keyword marvinBuiltin atomic_and atomic_or atomic_xor atomic_cas atomic_fence

" Identifiers: calls and CamelCase types, then the names that declarations introduce
" (where two matches start at the same place, the one defined later wins)
syn match marvinCamelType "\<[A-Z][A-Za-z0-9_]*\>"
syn match marvinFuncCall "\<[a-z_][A-Za-z0-9_]*\>\(\s*(\)\@="
syn match marvinFuncDecl "\(\<fn\s\+\)\@<=[A-Za-z_][A-Za-z0-9_]*"
syn match marvinTypeDecl "\(\<\(struct\|enum\)\s\+\)\@<=[A-Za-z_][A-Za-z0-9_]*"
syn match marvinConstDecl "\(\<const\s\+\)\@<=[A-Za-z_][A-Za-z0-9_]*"
syn match marvinModule "\(\<use\s\+\)\@<=std\.[A-Za-z_][A-Za-z0-9_]*"

" Strings & characters
syn match marvinEscape contained "\\\(x[0-9A-Fa-f]\{2}\|u{[0-9A-Fa-f]\+}\|[ntr0\\\"']\)"
syn region marvinString start=+"+ skip=+\\\\\|\\"+ end=+"+ contains=marvinEscape,@Spell
syn region marvinRawString start=+`+ end=+`+
syn match marvinChar "'\(\\\(x[0-9A-Fa-f]\{2}\|[ntr0\\'\"]\)\|[^'\\]\)'"

" Comments & formatter directives
syn keyword marvinTodo contained TODO FIXME XXX NOTE HACK
syn match marvinComment "//.*$" contains=marvinTodo,marvinFmtDirective,@Spell
syn match marvinFmtDirective "//\s*marvin fmt:\s*\(off\|on\)\>.*"

" A raw string may span many lines (a shader, a manifest): look far enough back for its start
syn sync minlines=500

" Highlight links
hi def link marvinComment      Comment
hi def link marvinFmtDirective PreProc
hi def link marvinTodo         Todo
hi def link marvinString       String
hi def link marvinRawString    String
hi def link marvinChar         Character
hi def link marvinEscape       SpecialChar
hi def link marvinNumber       Number
hi def link marvinLabel        Label
hi def link marvinKeyword      Keyword
hi def link marvinConditional  Conditional
hi def link marvinRepeat       Repeat
hi def link marvinStatement    Statement
hi def link marvinBoolean      Boolean
hi def link marvinConstant     Constant
hi def link marvinType         Type
hi def link marvinTypeDecl     Type
hi def link marvinCamelType    Type
hi def link marvinConstDecl    Constant
hi def link marvinModule       Include
hi def link marvinBuiltin      Special
hi def link marvinFuncDecl     Function
hi def link marvinFuncCall     Function
hi def link marvinOperator     Operator

let b:current_syntax = "marvin"
