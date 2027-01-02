# std.spatial

Use `std.spatial` to find nearby objects, pick a target, cull against a
camera or collect potentially colliding pairs. The index stores a copy
of each object's axis-aligned bounding box and its integer ID. Keep the
game objects in your own arrays.

## Choosing an index

| Constructor | Good starting point |
| --- | --- |
| `quadtree(world, capacity, max_depth)` | Sprites or map regions of different sizes, split along X and Y |
| `quadtree_xz(world, capacity, max_depth)` | Terrain, buildings and characters in a Y-up world |
| `octree(world, capacity, max_depth)` | Objects spread across all three dimensions |
| `spatial_hash_2d(capacity, cell_size)` | Neighbourhoods of similarly sized objects in the XY plane |
| `spatial_hash(capacity, cell_size)` | Small moving objects in 3D, including worlds without fixed borders |

All five constructors return a `SpatialIndex`. The split axes select
where to look. Final tests always use all three coordinates. For 2D games
use `spatial_rect(lo, hi)` to turn two `vec2` corners into an `Aabb` at Z = 0.
For an XZ quadtree include the full height of the level in `world`.

For rigid bodies with persistent contact pairs see the
[dynamic AABB tree](geometry.md#dynamic-aabb-tree) used by
[std.physics](physics.md#scaling-mixed-worlds). For triangles use the
[mesh BVH](geometry.md). A direct scan can be faster for small collections
or queries covering most of the world.

## Example

```marvin
use std.spatial

fn main() {
    world := spatial_rect(vec2(-100), vec2(100))
    map := quadtree(world, 256, 8)
    map.update(0, spatial_rect(vec2(1, 2), vec2(3, 4)))
    map.update(7, spatial_rect(vec2(10, 0), vec2(12, 1)))

    ids: [16]i64
    n := map.query(Sphere{vec3(0), 5}, ids[..])
    assert n == 1 && ids[0] == 0

    map.update(7, spatial_rect(vec2(2, 3), vec2(4, 5)))
    pairs: [8]SpatialPair
    assert map.overlap_pairs(pairs[..]) == 1
    assert pairs[0].a == 0 && pairs[0].b == 7
    assert map.remove(0)
    assert map.nearest(vec3(0), 5) == 7
}
```

## Storage and updates

Choose a capacity covering the highest ID plus one. Each ID is an `i64`
in `0..capacity`. Use finite ordered bounds at ordinary game scale. A zero `SpatialIndex` is an
empty, queryable index with no available slots. Construct one before
inserting objects. Allocate once in a suitable arena. Copies share backing
slices, so pass a pointer to functions that edit the index.

| Operation | Behaviour |
| --- | --- |
| `index.update(id, box)` | Insert or replace. Returns true if the entry was linked into a bucket, false if the bounds changed in place or stayed the same. Both outcomes store the new box. |
| `index.remove(id)` | Unlink the object and free empty branches. Returns false for missing or out-of-range IDs. |
| `index.clear()` | Remove every object and retain storage and configuration. Work scales with capacity. |
| `index.rebuild(boxes)` | Clear and insert a dense slice with IDs equal to its indices. |

After construction the operations above and all queries use existing
storage and the stack. Treat fields as read-only. `count` reports live
objects, `node_count` reports live tree nodes including the root, and
`outliers` reports entries tested separately on local searches. Finish
mutations before running concurrent read-only queries, and give each
reader its own output buffers.

## Queries

| Operation | Result |
| --- | --- |
| `index.query(region, ids)` | IDs of boxes touching or overlapping an `Aabb` |
| `index.query(sphere, ids)` | IDs of boxes within the radius of a `Sphere`, measured to the closest point |
| `index.query(view, ids)` | Conservative visibility using the six planes of a `Frustum` |
| `index.nearest(point, radius)` | Closest ID within the inclusive radius, or −1 |
| `index.cast_segment(origin, motion)` | Closest `(i64, SweepHit)` on the segment ending at `origin + motion`. A miss returns −1 and an empty hit. |
| `index.overlap_pairs(pairs)` | Each touching or overlapping pair once as `SpatialPair{a, b}` with `a < b` |

Buffer queries return the **total** number of matches, even for an empty
buffer. Read only the first `min(total, len(out))` elements. Traversal order
can change after edits. Nearest and segment ties choose the lowest ID.
These tests use the indexed boxes. Follow up with shape tests when a box
is only an approximation of a game object.

## Tuning

**Loose trees.** Use a depth from 0 to 24. Depth zero keeps a single
root. A leaf splits when a ninth object arrives, subject to depth and
storage limits. Child bounds are up to 1.5 times their normal width,
clipped to the parent. A moving box can stay in its leaf until it leaves
those bounds. A box too large for its chosen child stays at the parent.
Each tree reserves up to `2 * capacity + 1` live nodes. If that pool fills,
additional objects stay higher in the tree and remain searchable. Boxes
outside the root go on the outlier list. Expand the world on a later
rebuild with a new index if that list grows large.

**Hash grids.** Start with a positive finite cell size near the typical
object width. A box occupies one list at its minimum corner. Queries also
check the preceding cell along each indexed axis for objects crossing a
boundary. Hash collisions are filtered by cell coordinates. Boxes spanning
more than two cells on any indexed axis, or extending beyond ±1,048,576
cell widths from zero, go on the outlier list. Frustum queries and very
large grid queries scan the slots. A dense clump can make pair collection
quadratic on any of these indexes.

Run the [comparison](../../examples/spatial.marv) from the repository root
with `./build/marvin run examples/spatial.marv --count-memory`. It reports
reserved index bytes, times the initial rebuild separately, moves 1,000
of 10,000 objects per tick and checks a checksum of 512 neighbourhood
queries against a direct scan. With the current x86-64 layouts, reserving
10,000 IDs uses about 3.84 MB for either tree and 0.96 MB for either grid.
The test also checks that the update and search loops allocate nothing.
