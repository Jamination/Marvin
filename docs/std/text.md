# Reading custom text formats

Use `std.text` when your game owns the file format. A `TextCursor` holds a
borrowed `source: str` and a zero-based byte `offset: i64`. The module has no
file I/O or dependencies. You decide where spaces, comments and line endings
are allowed.

```marv
use std.text

fn main() {
    c := text_cursor("  fog = .025 # metres")
    c.skip_horizontal()
    if !c.keyword("fog") { return }
    c.skip_horizontal()
    if !c.consume('=') { return }
    c.skip_horizontal()
    density, ok := c.read_f32()
    if !ok {
        eprint(c.text_error("cave.level", "expected fog density"))
        return
    }
    c.skip_layout("#")
    if !c.at_end() {
        eprint(c.text_error("cave.level", "unexpected field"))
        return
    }
    print(density)
}
```

For a complete reader see the [marker example](../../examples/markers/main.marv)
and [sample cave file](../../examples/markers/mine.level). Run from the repository root.

```sh
./build/marvin run examples/markers/main.marv -- examples/markers/mine.level
./build/marvin test examples/markers/main.marv
```

## Reading and trying alternatives

All methods below take a `*TextCursor` receiver. The `read_*` methods return
`(value, bool)`. A false result from a reader, `consume` or `keyword` leaves
the cursor untouched. None skips leading whitespace automatically. Save a
position with `saved := c` and restore it with `c = saved` if a larger parse
fails. Only the source view and offset are copied. Restoring the cursor does
not undo allocations or changes to your game data.

| Method | Behaviour |
| --- | --- |
| `at_end()`, `remaining()` | End test and view of the unread suffix. |
| `peek_byte()` | Next byte as an `i64`, or -1 at end. Zero is a valid byte. |
| `consume(literal)` | Match and advance past a byte or nonempty string. Returns a boolean. |
| `keyword(name)` | Consume an exact ASCII identifier. For example, `spawn` leaves `spawnpoint` untouched. |
| `take_bytes(n)` | Return `(str, bool)` for exactly n bytes. Reject negative counts and short input. |
| `take_while(accept)` | Read a possibly empty prefix accepted by a `fn(u8) -> bool`, e.g. `is_digit`. |
| `take_until(delimiter)` | Read up to a string and leave it unconsumed. If absent, read to end. |
| `read_line()` | Read a line without its LF, CRLF or CR. Blank lines succeed. A final terminator adds no phantom line. |
| `read_word()` | Read a nonempty run of non-whitespace bytes, including punctuation. |
| `read_identifier()` | Read `[A-Za-z_][A-Za-z_0-9]*`. |
| `skip_horizontal()` | Skip ASCII space and tab, preserving line breaks. |
| `skip_space()` | Skip ASCII whitespace, including line breaks. |
| `skip_layout(comment)` | Skip whitespace and line comments starting with the supplied string. An empty string disables comments. |

When looping, consume a delimiter or otherwise advance after an empty match.
For example, `take_until(",")` returns an empty view at a comma. A cursor
operates on bytes and can split a UTF-8 code point.

## Numbers

`read_i64()` and `read_u64()` use the existing base-zero integer parsers.
Decimal and prefixed `0x`, `0b` and `0o` values are accepted. An unsigned read
rejects a minus sign. Overflow fails.

`read_f32()` and `read_f64()` accept signed decimal numbers with optional
fraction and exponent. They round directly to the requested precision.
Overflow to infinity fails. Underflow can produce zero.

Readers keep adjacent ASCII letters, digits, dots and underscores in the
token so malformed values such as `3e+`, `12oops` and `1.2.3` fail as a
whole. Other punctuation stays available to the caller. Check delimiters
and the end of the record in your own grammar. For suffixes like `250ms`,
read the digits with `take_while(is_digit)`, use `parse_i64` and then consume
the suffix explicitly.

## Strings and memory

`read_quoted()` reads a double-quoted byte string. Recognised escapes are
`\\`, `\"`, `\n`, `\r`, `\t`, `\0` and `\xHH` with exactly two hex digits.
Unknown escapes, raw CR or LF and missing closing quotes fail without advancing.
`quote_text(value)` writes a quoted representation to a new string. Arbitrary
bytes round-trip, including NUL and non-UTF-8 data.

Ordinary scanning and numeric reads require no arena allocations. Returned
views borrow the original bytes. Keep the source alive while using them, or
`clone` the fields you want to retain. A successful quoted read with escapes
allocates the decoded bytes in the active arena. Validation happens before
allocation. `quote_text` and `text_error` allocate their output.

## Error messages

`location()` returns a `TextLocation` with the byte offset, one-based line and
byte column, and a borrowed `excerpt` of the current line. Location lookup
scans from the start of the source. Call it when reporting a problem instead
of on every token. The two bytes of CRLF share the end-of-line position.

`text_error(path, message)` returns a string for your own log, editor or CLI.
It does not print or terminate the program. The caret preserves tabs and
approximates one display cell per UTF-8 code point. Combining characters and
wide glyphs can affect its alignment.

```text
mine.level:2:15: expected a coordinate
spawn "a" (0, bad, 2)
              ^
```
