# Stable objects and packed columns

`use std.storage` when you need a growable object pool with stable pointers or
want to update fields in separate contiguous arrays. Both use the existing
[generational Handle](mem.md#pool-and-handle). Your game owns the structs,
loops and update order. No registry or scheduler is required.

| Storage | Good fit | What can move |
| --- | --- | --- |
| `pool_new[T](cap)` in core | A known maximum, one array | No live object moves. A full pool rejects inserts. |
| `pool_growable[T](cap)` in core | A variable number of ordinary objects | Growth moves the item array. |
| `stable_pool[T](page_size)` | Objects whose addresses you need to retain | Growth moves metadata. Each object stays in its page until removal. |
| `soa_new(cap)` | Update loops that stream a subset of fields | Growth moves buffers. Removal fills a hole with the last row. |

## Stable pools

Create a pool with `stable_pool[T](page_size)` before growing it. A bare
`StablePool[T]{}` has no page size and cannot grow.

```marv
use std.storage

struct Door { open: bool }

fn main() {
    doors := stable_pool[Door](32)
    h := doors.insert(Door{})
    door := doors.get(h)
    doors.reserve(256)
    door.open = true
    assert doors.get(h) == door
    doors.remove(h)
    assert doors.get(h) == nil
}
```

The constructor returns a `StablePool[T]` with a positive page size in objects
and no allocated pages. The first growing insert adds one page. Future growth
adds one object page at a time. The separate slot metadata grows geometrically.
A small page size limits unused object space. Larger pages reduce the number
of allocations. A lookup checks the generation and uses the slot index to
select a page and offset.

`pool.get(h)` returns `*T` or `nil`. The pointer survives reservation, growth
and the removal of other objects. Stop using it immediately on removal, clear
or release of the owning memory. The next insert may reuse the exact address.
Use handles for references that might outlive their targets.

## Structure of arrays

```marv
use std.storage

fn main() {
    rows := soa_new(1024)
    x := rows.column[f32]()
    speed := rows.column[f32]()
    label := rows.column[str]()
    h := rows.insert()
    *speed.get(h) = 3.0
    *label.get(h) = "spark"

    positions := x.items()
    velocities := speed.items()
    for i in 0..len(positions) {
        positions[i] += velocities[i] * 0.016
    }
    assert rows.remove(h)
    assert speed.get(h) == nil
}
```

`soa_new(cap)` returns a stable `*SoA`. Register one `Column[T]` for each
field. The descriptor can be copied and stays valid as the table grows.
Each column owns a separate contiguous buffer. Adding a column allocates
storage for the table's current capacity and zeroes every element. Choose
types for which all-zero bytes are a valid initial state, or initialise
the fields before reading them. Empty element types are rejected.

- `rows.insert()` adds one zeroed row, including after reuse. The returned
  handle follows the row through compaction. `rows.index_of(h)` returns its
  current index or -1. **Never use `h.idx` as a column index.**
- `col.get(h)` resolves a handle to a field pointer or `nil`. `col.items()`
  exposes a mutable `[]T` with precisely the live rows. Take slices once
  before a loop. Unrelated columns need no memory traffic in that loop.
- `rows.remove(h)` moves the last live element of every column into the gap
  and fixes its handle mapping. Iterate backwards when removing rows during
  traversal, or collect handles and remove them after the loop.
- Reacquire indices, field pointers and slices after structural edits. Treat
  the table and its internal buffers as implementation state. Keep the
  original table pointer rather than copying its contents.

## Shared operations and costs

| Operation | Semantics |
| --- | --- |
| `count()` | Number of live entries, O(1). |
| `capacity()` | Number of physical slots, including any permanently retired slots. |
| `reserve(n)` | Preallocate at least n slots. Pages round up to whole pages. Column growth copies all live fields. |
| `insert(value)` on pools or `insert()` on rows | Can grow. Returns a pool-local `Handle`. |
| `try_insert(value)` or `try_insert()` | Never grows. Returns `Handle{}` if full. Check `h.gen != 0` for success. |
| `is_valid(h)` | O(1) check for a live generation. |
| `handles()` | Borrowed dense list of live handles. Treat as read-only and reacquire after edits. Order can change on removal. |
| `remove(h)` | False for stale or zero handles. O(1) for a pool, up to one row of copies for columns. |
| `clear()` | Invalidates all handles in O(live count), keeping storage for reuse. |

Each live index stores a slot-to-row mapping, generation, free-list storage
and a dense handle array. Resizing can leave old metadata and column buffers
in the arena. No operation destroys resources held by an object or row.
Release such resources explicitly before removing them.

Handles contain only a slot and generation. **Keep each handle with its
original pool or table.** A different owner may issue identical bits.
Removal and clear advance the generation. An exhausted slot is permanently
retired before its counter can wrap. The index space is limited to 2^32 slots,
subject to address space and available memory.

Reserve long-lived storage in a long-lived arena. Growth allocates from the
currently active arena. During frame scratch scopes use `try_insert` on
preallocated storage. No structural mutation is safe while another thread
is reading or writing the collection. Parallel loops can process disjoint
elements of fixed slices with [std.jobs](jobs.md).

The [spark example](../../examples/storage.marv) combines stable emitters, a
fixed budget for particles, a vectorisable physics loop and removal by handle.

## Generate columns from a struct

```marvin
use std.storage

struct Spark { height: f32, speed: f32, owner: Handle }

fn main() {
    sparks := soa[Spark](1024)
    h := sparks.rows.insert()
    *sparks.cols.speed.get(h) = 3.0
    y := sparks.cols.height.items()
    v := sparks.cols.speed.items()
    for i in 0..len(y) { y[i] += v[i] * 0.016 }
    assert sparks.rows.remove(h)
}
```

`soa[T](capacity)` returns a `SoaTable[T]`. Its `rows` pointer owns the same
table as `soa_new`. The compiler gives `cols` one `Column[FieldType]` for
each named field of the concrete struct, in declaration order. Each column
is registered once at construction. Access uses ordinary typed fields with
no name lookup. A field named `rows` is available as `table.cols.rows`.

Use a nonempty struct with nonzero-sized fields. Nested records stay whole.
Bit-fields use their declared integer or boolean type in a column. This is a
storage layout choice for new rows. It does not transpose an existing array.
Copies of the descriptor share the same table. Use the manual API above to
select only some fields or add columns dynamically.
