#!/usr/bin/env python3
"""Generate std.sdl3 on 64-bit Linux using SDL3 headers and clang.cindex."""
from pathlib import Path
import argparse
import re
import subprocess
import tempfile

import clang.cindex as clang

K = clang.CursorKind
T = clang.TypeKind
ROOT = Path(__file__).resolve().parents[1]
HEADERS = """#define SDL_MAIN_HANDLED
#define SDL_DISABLE_OLD_NAMES
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#include <SDL3/SDL_vulkan.h>
"""
FLAGS = ['-std=c17', '-I' + subprocess.check_output(
    ['clang', '-print-resource-dir'], text=True).strip() + '/include']
KEYWORDS = set('fn struct enum const test use if else while loop for in return break continue assert true false nil match by defer inline noinline extern priv when'.split())
SCALAR = {'void': '', '_Bool': 'bool', 'char': 'u8', 'signed char': 'i8',
          'unsigned char': 'u8', 'short': 'i16', 'unsigned short': 'u16',
          'int': 'i32', 'unsigned int': 'u32', 'long': 'i64',
          'unsigned long': 'u64', 'long long': 'i64', 'unsigned long long': 'u64',
          'float': 'f32', 'double': 'f64'}


def parse(source):
    tu = clang.Index.create().parse('bindings.c', args=FLAGS,
                                    unsaved_files=[('bindings.c', source)])
    for diagnostic in tu.diagnostics:
        if diagnostic.severity >= clang.Diagnostic.Error:
            raise RuntimeError(str(diagnostic))
    return tu


def ident(name):
    return name + '_' if name in KEYWORDS else name


def enum_type(name):
    # SDL_Event.type and the public event filter APIs use Uint32.
    return 'u32' if name == 'SDL_EventType' else 'i32'


# These public SDL names already include a pointer in C. Use their public
# spelling for the Marvin marker type, including in nested callback types.
POINTER_HANDLES = {'SDL_GLContext', 'SDL_iconv_t', 'SDL_MetalView',
                   'SDL_EGLDisplay', 'SDL_EGLConfig', 'SDL_EGLSurface'}


def opaque_handles(decls):
    # SDL_Texture and SDL_Surface have both a forward declaration and a
    # definition. Their public fields must remain visible.
    names = set()
    for d in decls:
        if d.kind != K.TYPEDEF_DECL or not d.spelling.startswith('SDL_'):
            continue
        c = d.type.get_canonical()
        if d.spelling in POINTER_HANDLES:
            assert c.kind == T.POINTER
            names.add(d.spelling)
        elif c.kind == T.RECORD and c.get_size() < 0:
            names.add(c.get_declaration().spelling)
    return sorted(names)


def marv(t, windows=False):
    name = t.spelling.removeprefix('const ')
    if name == 'VkSurfaceKHR':
        return 'u64'
    if name in POINTER_HANDLES:
        return '*' + name
    if name == 'SDL_FunctionPointer':
        return '*u8'
    if windows and name in ('long', 'unsigned long', 'wchar_t'):
        return {'long': 'i32', 'unsigned long': 'u32', 'wchar_t': 'u16'}[name]
    if t.kind == T.POINTER:
        inner = t.get_pointee()
        canon = inner.get_canonical()
        if canon.kind == T.VOID:
            return '*void'
        if canon.kind == T.FUNCTIONPROTO:
            # Canonical function types erase typedefs such as SDL_EGLDisplay.
            proto = inner if inner.kind == T.FUNCTIONPROTO else canon
            params = ', '.join(marv(a, windows) for a in proto.argument_types())
            result = marv(proto.get_result(), windows)
            return 'fn(' + params + ')' + (' -> ' + result if result else '')
        if canon.kind == T.RECORD and canon.get_size() < 0:
            tag = canon.get_declaration().spelling
            # Foreign records (notably Vulkan) keep their existing std.vk ABI.
            return '*' + tag if tag.startswith('SDL_') else '*u8'
        return '*' + marv(inner, windows)
    if t.kind == T.INCOMPLETEARRAY:
        return "*" + marv(t.element_type, windows)
    if t.kind == T.CONSTANTARRAY:
        return f'[{t.element_count}]' + marv(t.element_type, windows)
    c = t.get_canonical()
    if c.kind == T.ENUM:
        return enum_type(c.get_declaration().spelling)
    if c.kind == T.RECORD:
        if c.get_declaration().is_anonymous():
            assert c.get_size() == 12 and c.get_align() == 4
            return '[3]i32'
        return c.get_declaration().spelling
    if c.kind == T.POINTER:
        if t.kind == T.TYPEDEF and c.get_pointee().kind == T.FUNCTIONPROTO:
            return marv(t.get_declaration().underlying_typedef_type, windows)
        return marv(c, windows)
    return SCALAR[c.spelling.removeprefix('const ').removeprefix('volatile ')]


def macro_constants():
    # Ask clang to fold expressions, including combined modifiers and key masks.
    text = subprocess.check_output(['clang', *FLAGS, '-dM', '-E', '-x', 'c', '-'],
                                   input=HEADERS, text=True)
    expr = []
    constants = {}
    for line in text.splitlines():
        m = re.fullmatch(r'#define (SDLK?_[A-Z0-9_]+) (.+)', line)
        if not m:
            continue
        name, value = m.groups()
        if name.startswith(('SDL_PLATFORM_', 'SDL_ASSERT_', 'SDL_ICONV_', 'SDL_MAX_', 'SDL_MIN_')):
            continue
        if value.startswith('"') and value.endswith('"'):
            constants[name] = f'const {name} = {value}'
        elif re.fullmatch(r'[0-9]+\.[0-9]+([eE][-+]?\d+)?[fF]?', value):
            ty = 'f32' if value[-1] in 'fF' else 'f64'
            constants[name] = f"const {name}: {ty} = {value.rstrip('fF')}"
        elif re.match(r'[-(0-9]|SDL_(UINT|BUTTON_MASK|VERSIONNUM|WINDOWPOS_)', value):
            expr.append(name)
    src = HEADERS + '\n'.join(f'enum {{ probe_{n} = {n} }};' for n in expr)
    for decl in parse(src).cursor.get_children():
        if decl.kind != K.ENUM_DECL or decl.location.file.name != 'bindings.c':
            continue
        item = next(decl.get_children())
        name = item.spelling.removeprefix('probe_')
        v = item.enum_value
        ty = 'u32'
        if name.startswith('SDL_WINDOW_') and not name.startswith('SDL_WINDOW_SURFACE_') or name.endswith('_TOUCHID'):
            ty = 'u64'
        elif name.startswith('SDL_KMOD_'):
            ty = 'u16'
        elif name.startswith(('SDL_HAT_', 'SDL_GPU_COLORCOMPONENT_')) or re.fullmatch(
                r'SDL_(BUTTON_(LEFT|MIDDLE|RIGHT|X1|X2)|ALPHA_(OPAQUE|TRANSPARENT))', name):
            ty = 'u8'
        elif name.startswith(('SDL_WINDOWPOS_', 'SDL_RENDERER_VSYNC_', 'SDL_WINDOW_SURFACE_', 'SDL_JOYSTICK_AXIS_', 'SDL_VERSION', 'SDL_MAJOR_', 'SDL_MINOR_', 'SDL_MICRO_')) or v < 0:
            ty = 'i32'
        constants[name] = f'const {name}: {ty} = {v}'
    return [constants[n] for n in sorted(constants)]


def record(d):
    name = d.spelling
    fields = list(d.type.get_fields())
    if d.kind == K.UNION_DECL:
        # Preserve the discriminant and force the union's native alignment.
        ty = marv(fields[0].type)
        pad = 8 - fields[0].type.get_size()
        assert d.type.get_align() == 8
        yield f'struct {name} {{ type: {ty}, reserved_bytes: [{pad}]u8, payload: [{d.type.get_size() // 8 - 1}]u64 }}'
        for f in fields[1:]:
            if f.spelling != 'padding':
                target = marv(f.type)
                yield f'fn {name}_{f.spelling}(e: *{name}) -> *{target} {{ return cast[*{target}](e) }}'
        return
    yield f'struct {name} {{'
    for f in fields:
        ty = marv(f.type)
        if 'wchar_t' in f.type.spelling:
            ty = '*u8'  # opaque wide string, width differs on Windows
        yield f'    {ident(f.spelling)}: {ty}'
    yield '}'


def signature(d, windows):
    params = [f'{ident(a.spelling or "arg" + str(i))}: {marv(a.type, windows)}'
              for i, a in enumerate(d.get_arguments())]
    if d.type.is_function_variadic():
        params.append('...')
    result = marv(d.result_type, windows)
    return f'extern SDL3_LIB fn {d.spelling}({", ".join(params)})' + (' -> ' + result if result else '')


def generate(decls):
    header = next(d.location.file.name for d in decls if d.location.file.name.endswith('SDL_stdinc.h'))
    license_text = Path(header).with_name('SDL.h').read_text().split('*/', 1)[0] + '*/'
    yield '// std.sdl3: Marvin bindings generated from SDL headers by tools/gen_sdl3.py.'
    yield '// Adapted declarations, not original SDL source. See docs/std/sdl3.md.'
    yield from ("//" + line for line in license_text.splitlines())
    yield '''when TARGET_OS == Windows {
    priv const SDL3_LIB = "SDL3.dll"
} else when TARGET_OS == MacOS {
    priv const SDL3_LIB = "libSDL3.0.dylib"
} else {
    priv const SDL3_LIB = "libSDL3.so.0"
}'''
    yield ''
    yield '// Opaque SDL handles. Only use pointers returned by SDL.'
    for name in opaque_handles(decls):
        yield f'struct {name} {{}}'
    yield ''
    yield from macro_constants()
    previous = ''
    for d in decls:
        if d.kind == K.ENUM_DECL:
            yield '\n// ' + d.spelling
            for item in d.get_children():
                if item.kind == K.ENUM_CONSTANT_DECL:
                    yield f'const {item.spelling}: {enum_type(d.spelling)} = {item.enum_value}'
        elif d.kind in (K.STRUCT_DECL, K.UNION_DECL) and d.is_definition():
            yield ''
            yield from record(d)
        elif d.kind == K.FUNCTION_DECL and d.storage_class == clang.StorageClass.EXTERN:
            if d.spelling == 'SDL_main' or 'va_list' in d.type.spelling:
                continue
            header = Path(d.location.file.name).name
            if previous != header:
                yield '\n// ' + header
                previous = header
            native = signature(d, False)
            win = signature(d, True)
            if any(t.get_canonical().kind == T.RECORD for t in [d.result_type, *d.type.argument_types()]):
                # WebAssembly imports accept scalars only.
                yield 'when TARGET_ARCH != Wasm32 {\n    ' + native + '\n}'
            elif d.spelling.startswith(('SDL_SetLinux', 'SDL_SetX11')):
                yield 'when TARGET_OS == Linux {\n    ' + native + '\n}'
            elif native != win:
                yield 'when TARGET_OS == Windows {\n    ' + win + '\n} else {\n    ' + native + '\n}'
            else:
                yield native


    yield '''
// C header conveniences for programs with an ordinary Marvin entry point.
fn sdl_error() -> str { return from_cstr(SDL_GetError()) }
fn SDL_VERSIONNUM(major: i32, minor: i32, patch: i32) -> i32 {
    return major * 1000000 + minor * 1000 + patch
}
fn SDL_VERSIONNUM_MAJOR(v: i32) -> i32 { return v / 1000000 }
fn SDL_VERSIONNUM_MINOR(v: i32) -> i32 { return v / 1000 % 1000 }
fn SDL_VERSIONNUM_MICRO(v: i32) -> i32 { return v % 1000 }
fn SDL_BUTTON_MASK(button: u8) -> u32 {
    if button == 0 || button > 32 { return 0 }
    return u32(1) << u32(button - 1)
}
fn SDL_AUDIO_BITSIZE(format: i32) -> i32 { return format & 255 }
fn SDL_AUDIO_BYTESIZE(format: i32) -> i32 { return SDL_AUDIO_BITSIZE(format) / 8 }
fn SDL_AUDIO_FRAMESIZE(spec: *SDL_AudioSpec) -> i32 { return SDL_AUDIO_BYTESIZE(spec.format) * spec.channels }
fn SDL_CreateThread(entry: fn(*void) -> i32, name: *u8, data: *void) -> *SDL_Thread {
    return SDL_CreateThreadRuntime(entry, name, data, nil, nil)
}
fn SDL_CreateThreadWithProperties(props: u32) -> *SDL_Thread {
    return SDL_CreateThreadWithPropertiesRuntime(props, nil, nil)
}'''


def verify(decls, output):
    """Compare the bundled module with the host C ABI without linking a C shim."""
    import ctypes
    lib = ctypes.CDLL('libSDL3.so.0')
    symbols = set(re.findall(r'extern SDL3_LIB fn (\w+)', output))
    for symbol in sorted(symbols):
        getattr(lib, symbol)
    probes = ['use std.sdl3', 'fn main() {']
    for d in decls:
        if d.kind not in (K.STRUCT_DECL, K.UNION_DECL) or not d.is_definition():
            continue
        name = d.spelling
        probes.append(f'    assert (sizeof[{name}]() == {d.type.get_size()})')
        if d.kind == K.STRUCT_DECL:
            for f in d.type.get_fields():
                offset = f.get_field_offsetof()
                assert offset >= 0 and offset % 8 == 0
                probes.append(f'    assert (offsetof[{name}]({ident(f.spelling)}) == {offset // 8})')
    probes.append('}')
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / 'abi.marv'
        src.write_text('\n'.join(probes) + '\n')
        subprocess.run([ROOT / 'build/marvin', 'run', src], check=True)
    print(f'{len(symbols)} symbols and {len(probes) - 3} layout checks passed')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='verify instead of updating the module')
    args = parser.parse_args()
    tu = parse(HEADERS)
    decls = [d for d in tu.cursor.get_children() if d.location.file and '/SDL3/' in d.location.file.name]
    output = '\n'.join(generate(decls)) + '\n'
    path = ROOT / 'std/sdl3.marv'
    if args.check:
        if path.read_text() != output:
            raise SystemExit('std.sdl3 differs from installed headers or generator output')
        verify(decls, output)
    else:
        path.write_text(output)
