# Count temporary work even after release. Concurrent worker measurements are independent.
set -eu
compiler=$(realpath "$1")
cd "$2"
cat >stats.marv <<'MARV'
use std.os
fn worker(out: *MemoryStats) {
    start := memory_stats()
    _ = alloc[u8](3000)
    *out = memory_since(start)
}
fn main() {
    a := arena_new(128)
    start := memory_stats()
    m := mark()
    buf := alloc[u32](10)
    copy(buf[2..], buf[..5])
    small := a.alloc[u32](3)
    copy(small, buf)
    release(m)
    a.reset()
    stats := memory_since(start)
    if MEMORY_COUNTING {
        assert stats.allocations == 2 && stats.allocated_bytes == 52
        assert stats.copies == 2 && stats.copied_bytes == 32
        result: MemoryStats
        before := memory_stats()
        t, ok := thread_spawn(worker, &result)
        assert ok
        thread_join(&t)
        assert result.allocations == 1 && result.allocated_bytes == 3000
        assert memory_since(before).allocated_bytes < 3000
    } else {
        assert stats == MemoryStats{}
    }
}
MARV
"$compiler" run stats.marv
"$compiler" run stats.marv --count-memory
"$compiler" run stats.marv --count-memory -O0
