# Binary readers and writers

`use std.binary` to define a file or packet layout one field at a time. Both
cursors borrow a byte slice. No allocation, alignment padding or length prefix
is added by these operations.

```marvin
use std.binary

fn main() {
    buf := alloc[u8](6)
    w := binary_writer(buf, LittleEndian)
    assert w.write_u16(7) && w.write_f32(1.5)

    r := binary_reader(w.written(), LittleEndian)
    id, ok := r.read_u16()
    assert ok && id == 7
    speed, valid := r.read_f32()
    assert valid && speed == 1.5
}
```

- `binary_reader(data, order)` and `binary_writer(data, order)` start at
  byte offset zero. Choose `LittleEndian` or `BigEndian`. A zero cursor has
  an empty buffer and little-endian order.
- `read_u32()` returns `(u32, bool)`. `write_u32(value)` returns `bool`.
  The same pairs exist for `u8`, `i8`, `u16`, `i16`, `i32`, `u64`, `i64`, `f32`
  and `f64`. Signed integers use two's complement. Float bits are preserved.
- `read_bytes(n)` returns a borrowed slice and success flag. `write_bytes(bytes)`
  copies a slice. `written()` borrows the prefix up to the writer's `offset`.
- A failed operation returns false and leaves the offset and destination
  unchanged, even with `--unchecked`. A failed read returns zero or an empty
  slice. Report the current offset when rejecting a truncated record.
- To parse a whole record transactionally, try a copy of the reader and assign
  it back on success. Copies of a writer still share the underlying bytes.
  Validate counts before allocating from untrusted lengths.
