# std.rudp: reliable UDP for real-time games

`use std.rudp`. Source: `std/rudp.marv` (pure Marvin on top of [std.net](net.md)'s UDP
sockets; the same on Linux and Windows, static and libc-free on Linux). Connections over UDP
in the manner of ENet: each message is sent **reliable** (arrives once, in order on its
channel), **unreliable** (may be lost, never twice) or **sequenced** (may be lost, never older
than the newest delivered: "latest wins", what game state wants), on up to 64 independent
channels per connection. Large messages are fragmented, small ones and acknowledgements share
datagrams, lost data is resent, a congestion window keeps a slow or lossy link from being
flooded, and dead peers are noticed.

There are no threads and no timers of its own: everything happens inside `rudp_service`
(read, send what is due, return one event) and `rudp_flush`. A host serves hundreds of peers
(lookups are hash tables); in steady state nothing is allocated per packet. **Not encrypted
and not authenticated** beyond the connection id, unless the program gives it a
[transform](#transform-encryption-below-the-headers) of whole datagrams: see
[Security](#security).

```
use std.rudp
use std.net

fn main() {
    h, ok := rudp_host_create(any4(7777), 128, 2, rudp_config())   // server: 128 peers, 2 channels
    if !ok {
        eprint(fmt("cannot bind: ", error_text(io_error())))
        return
    }
    ev: RudpEvent
    loop {
        // one frame: every event, then the game; replies go out with the last call
        while rudp_service(h, 16_000_000, &ev) {          // waits up to 16 ms for the first
            match ev.kind {
                RudpConnect => print("hello", fmt_addr(ev.peer.addr))
                RudpReceive => rudp_send(ev.peer, ev.channel, ev.flags, ev.data)   // echo
                RudpDisconnect => print("bye", fmt_addr(ev.peer.addr), ev.reason)
                _ => {}
            }
        }
    }
}
```

A client is the same with
`rudp_host_create(any4(0), 1, 2, cfg)`, `p := rudp_connect(h, server_addr, 0)`, then
`rudp_send(p, ...)` once its `RudpConnect` event has come. `examples/rudp_echo.marv` is a
complete server and client.

## Hosts and connections

| Declaration | Description |
|-------------|-------------|
| `rudp_config() -> RudpConfig` | The defaults (below). A field left 0 also means its default. |
| `rudp_host_create(bind: Addr, max_peers: i64, channels: i64, cfg: RudpConfig) -> (*RudpHost, bool)` | A host bound to `bind` (server: its port; client: `any4(0)`), room for `max_peers` (1..65535) connections of `channels` (1..64) channels. `(nil, false)` with `io_error()` if the socket cannot be bound (22: arguments out of range). |
| `rudp_host_destroy(h)` | Tells every connected peer at once (as `rudp_disconnect_now`, no events), closes the socket, gives back all the host's memory. Nothing of the host may be used afterwards. |
| `rudp_connect(h, to: Addr, data: u32) -> *RudpPeer` | Starts a connection; the server sees `data` in its `RudpConnect` event (`ev.code`). The peer is `RudpConnecting` until `RudpConnect`, or a `RudpDisconnect` with `RudpTimeout` (no answer within `connect_timeout_ms`) or `RudpRejected` (`ev.code`: `RUDP_REJECT_FULL` 1, `RUDP_REJECT_VERSION` 2, `RUDP_REJECT_CONFIG` 3). `nil` if every slot is in use or `to` already has a peer. |
| `rudp_disconnect(p, data: u32)` | Graceful: what is queued is delivered first; then the other side gets `RudpDisconnect` (`RudpRemote`, code `data`) and this side one with `RudpLocal`. Nothing more can be sent on `p`. |
| `rudp_disconnect_now(p, data: u32)` | At once: one datagram tells the other side (if it arrives); queued data is dropped, no event follows here, the slot is free at once. |
| `rudp_socket(h) -> Socket` | The UDP socket, to wait on it in the program's own `poll` set next to TCP sockets (`POLL_READ`: call `rudp_service`). `Socket{}` for a host of an in-memory network. |
| `rudp_memory(h) -> i64` | Bytes the host has taken from its region; it stops growing once the traffic has reached its usual peak. |

`struct RudpHost` has `peers: []RudpPeer` (every slot; look at `state`), `stats:
RudpHostStats`, `addr` (the bound address, with the port the system chose), `channels`, and
`cfg` (with the defaults filled in); the other fields are internal. `struct RudpPeer` has
`user: i64` (free for the program: an index, or a pointer as `i64`), `addr`, `state`
(`RudpFree`, `RudpConnecting`, `RudpConnected`, `RudpDisconnecting`, `RudpZombie`), `conn_id`,
`channels` and `mtu` (the smaller values of both sides), `index`, `host`, and `stats`. A peer
pointer stays valid as long as the host; after its `RudpDisconnect` event has been returned
the slot may be reused for a new connection.

Any host takes incoming connections while it has free slots, unless `cfg.refuse_incoming` is
set (a client should set it).

## Sending

| Declaration | Description |
|-------------|-------------|
| `rudp_send(p, channel: i64, flags: i64, data: []u8) -> bool` | Queues a copy of `data` with exactly one of `RUDP_RELIABLE`, `RUDP_UNRELIABLE`, `RUDP_SEQUENCED`; it goes out with the next `rudp_service` / `rudp_flush`. `false`, nothing queued: not connected, wrong channel or flags, larger than this host's or the other side's limit, or the queue is full (back-pressure: send later). |
| `rudp_broadcast(h, channel, flags, data) -> i64` | The same to every connected peer: how many took it. |
| `rudp_flush(h)` | Sends what is due now, without reading (normally `rudp_service` does it). |

- **Reliable** messages up to `max_message` (default 1 MiB), cut into fragments and put
  together again; ordered within their channel only, so a loss on one channel never holds up
  another. **Unreliable / sequenced** messages up to `max_unreliable` (default 16 KiB); a
  fragmented one arrives whole or not at all.
- **Back-pressure.** Reliable data waits in the peer's queue until acknowledged; past
  `max_send_queue` bytes of buffers (4 MiB) `rudp_send` returns `false`. Unreliable and
  sequenced messages wait only until the next flush: what the congestion window or bandwidth
  limit cannot take then is dropped (`stats.dropped`), never delayed; they have their own
  limit (a quarter of `max_send_queue`), so a reliable backlog never refuses them. Empty
  messages are allowed.
- The other side's limits are learnt in the handshake: `rudp_send` refuses what it would not
  accept.

## Events

| Declaration | Description |
|-------------|-------------|
| `rudp_service(h, timeout_ns: i64, ev: *RudpEvent) -> bool` | The next event. When none is queued: reads what has arrived, sends what is due, and waits up to `timeout_ns` for one (0: never waits; a host with an injected clock or an in-memory network never waits). `false`: nothing (`ev.kind` is `RudpNone`). |
| `struct RudpEvent { kind, peer, channel, flags, data, code, reason }` | `RudpConnect` (on the server `code` is the client's data), `RudpReceive` (`channel`, `flags` = how it was sent, `data`), `RudpDisconnect` (`reason`, `code`). |

- `ev.data` stays valid until the next `rudp_service` of the host (calls of `rudp_send` in
  between are fine: echoing `ev.data` works).
- Call `rudp_service` until it returns `false`, every frame. It sends only when its queue of
  events is empty, so the replies queued while handling the events go out together, with the
  acknowledgements, in as few datagrams as possible.
- `enum RudpReason`: `RudpRemote` (the other side disconnected), `RudpLocal` (our graceful
  disconnect completed), `RudpTimeout` (silent for `timeout_ms`, reliable data unacknowledged
  that long, or no answer to a connect), `RudpRejected`, `RudpViolation` (the other side sent
  fragments that do not fit together).

## Configuration

| Field of `RudpConfig` | Default | Meaning |
|---|---|---|
| `mtu` | 1200 | largest datagram (UDP payload) sent, 256..65507; the smaller of both sides is used |
| `max_message` | 1 MiB | largest reliable message |
| `max_unreliable` | 16 KiB | largest unreliable / sequenced message (at most 64 fragments) |
| `max_send_queue` | 4 MiB | reliable buffers per peer queued or unacknowledged before `rudp_send` refuses |
| `max_recv_buffer` | 4 MiB | buffers held for one peer's incoming data (out of order, being assembled, not yet returned) |
| `max_memory` | 256 MiB | message buffers of the whole host (allocated as needed, reused, never more) |
| `max_cwnd` | 1 MiB | largest congestion window |
| `bandwidth` | 0 | bytes per second sent to one peer, 0: no limit of its own |
| `timeout_ms` | 10000 | a peer silent, or with reliable data unacknowledged, this long is gone |
| `connect_timeout_ms` | 5000 | `rudp_connect` gives up |
| `ping_ms` | 500 | keep-alive after this long without other data |
| `min_rto_ms`, `max_rto_ms` | 30, 2000 | bounds of the retransmission timeout |
| `cookie_ms` | 30000 | the handshake secret rotates this often (a cookie is good for one to two periods) |
| `refuse_incoming` | false | take no connections |
| `seed` | 0 | 0: secrets, salts and connection ids from the system's random numbers (`random_bytes`); else from this seed (tests) |
| `start_seq` | 0 | first packet and message numbers (tests of wraparound) |
| `clock` | nil | nil: the system clock; else the time in nanoseconds is read from `*clock` (tests) |
| `net` | nil | nil: a UDP socket; else a place in this in-memory network |
| `sim` | off | the link simulator, below |
| `seal`, `open`, `transform_ctx`, `overhead` | nil, nil, nil, 0 | a transform of whole datagrams (encryption), below |

Limits on memory: received data for one peer never takes more than `max_recv_buffer`; data
beyond it is not acknowledged, so the sender backs off and resends later. To receive several
large reliable messages on different channels at the same time, `max_recv_buffer` must hold
them all (else the transfer stalls and ends after `timeout_ms`).

## Statistics

`peer.stats` (`RudpPeerStats`): `rtt_ms`, `rtt_var_ms` (smoothed round trip and its deviation;
0 until measured), `loss` (smoothed fraction of packets lost, 0..1, for all traffic),
`bytes_sent`, `bytes_received`, `packets_sent`, `packets_received`, `packets_lost`,
`messages_sent`, `messages_received`, `resent` (reliable fragments sent again), `dropped`
(unreliable messages dropped unsent), and the gauges `send_queue`, `recv_buffered`,
`in_flight`, `cwnd` (bytes). `h.stats` (`RudpHostStats`): `peers`, bytes and packets both
ways, `invalid` (datagrams dropped as malformed or unknown), `duplicates`, `challenges`,
`rejected`, `no_memory`, `sim_dropped`, `open_failed` and `seal_failed` (datagrams the
transform refused), `memory` (message buffers allocated).

## Transform: encryption below the headers

`cfg.seal` and `cfg.open` turn every datagram the host sends and receives, the handshake
included, into another one: the program's encryption and authentication of whole datagrams,
below every header of rudp, so that nothing of the connection (ids, packet numbers, acks,
frames) is readable or can be forged on the wire.

```
seal: fn(ctx: *void, to: Addr, peer: *RudpPeer, plain: []u8, out: []u8) -> i64
open: fn(ctx: *void, from: Addr, peer: *RudpPeer, wire: []u8, out: []u8) -> i64
transform_ctx: *void      // passed as ctx
overhead: i64           // the most bytes seal adds to a datagram
```

- `seal` writes the datagram that goes on the wire into `out` (`len(out)` is `cfg.mtu`) and
  returns its length; `open` writes the datagram rudp reads into `out` and returns its length.
  A negative result drops the datagram silently: counted in `stats.seal_failed` /
  `stats.open_failed`, nothing else happens. A datagram `open` refuses is never looked at: it
  gets no answer, makes no peer, changes no state.
- `peer` is the peer of that address, or `nil` when there is none: the server's side of the
  handshake (CONNECT, CHALLENGE; the peer is made on a valid RESPONSE), and a connection's
  first datagram from a new address (NAT rebinding: the transform must then find the key
  another way, say from an id it puts in its own header). The client's peer exists from
  `rudp_connect` on, in state `RudpConnecting`. Keep per-peer keys in a table of the program
  (`peer.user` may hold its index).
- `overhead`: rudp builds its datagrams at most `mtu - overhead` bytes long (also in the
  handshake's MTU, so fragmentation is right: frequent messages should stay under
  `mtu - overhead - 29` bytes), and a sealed datagram is then at most `mtu`. Both sides should
  use the same `mtu` and `overhead`. `mtu - overhead` must be at least 256.
- Both functions or neither (else `rudp_host_create` fails with `io_error()` 22); they must not
  call functions of std.rudp. Under the link simulator, datagrams are sealed before the
  simulated link (a duplicated datagram is the same sealed bytes twice: the transform's replay
  protection, if it has one, sees it).
- The handshake keeps its properties: no answer before the address is proven is larger than
  the request when both sides add the same overhead.

A typical design: a key exchange of the program's own first (X25519 of
[std.crypto](crypto.md), over TCP or as the first datagrams of `seal` / `open` with a
`peer == nil` state of their own), then ChaCha20-Poly1305 per datagram with a 64-bit counter
as the nonce and the counter in clear in front: `overhead` 8 + 16 bytes;
`chacha20_poly1305_open` refuses tampered and forged datagrams, and a window of counters seen
refuses replays. `tests/std/rudp_seal.marv` shows the mechanics with a toy cipher.

## Testing: link simulator and in-memory network

`cfg.sim` (`RudpSim`) applies to every datagram the host sends, deterministic from its `seed`,
with real sockets and in memory alike: `enabled`, `loss_pct`, `dup_pct`, `reorder_pct` (held
back `reorder_ms` longer), `latency_ms` plus a uniform `0..=jitter_ms`, `bandwidth` (bytes per
second, with a queue of `queue_ms`, default 1000, beyond which datagrams are dropped). Delayed
datagrams leave in a later `rudp_service` / `rudp_flush`.

| Declaration | Description |
|-------------|-------------|
| `rudp_net(max_hosts: i64) -> *RudpNet` | An in-memory network: hosts created with `cfg.net` exchange datagrams through it in one thread, with the time `net.now` (nanoseconds) the test advances. A host bound to port 0 gets one from 50000 up. |
| `rudp_net_send(n, from: Addr, to: Addr, data) -> bool` | Delivers a raw datagram as if from `from` (fuzzers, spoofing tests). |
| `rudp_net_recv(n, buf) -> (i64, Addr, Addr)` | With `n.keep` set, datagrams sent to an address without a host are kept (the last 64, up to 2048 bytes each): the oldest, as (length, from, to); -1 if none. |

```
net := rudp_net(2)
cfg := rudp_config()
cfg.net = net
cfg.sim = RudpSim{enabled: true, loss_pct: 5.0, latency_ms: 20, seed: 1}
srv, _ := rudp_host_create(ipv4(10, 0, 0, 1, 7000), 4, 2, cfg)
cli, _ := rudp_host_create(any4(0), 1, 2, cfg)
p := rudp_connect(cli, srv.addr, 0)
ev: RudpEvent
for _ in 0..1000 {
    net.now += 1_000_000                       // one simulated millisecond
    while rudp_service(srv, 0, &ev) {}            // handle the events here
    while rudp_service(cli, 0, &ev) {}
}
```

## Which channel kind for what

- **Sequenced**: game state, positions, snapshots, input state: only the newest matters, a
  late one is useless. Delta-compress against a snapshot the other side has acknowledged in
  your own messages.
- **Reliable**: events that must happen once and in order (chat, spawn and death, inventory,
  RPCs), level downloads. Give unrelated streams separate channels: each orders only itself.
- **Unreliable**: one-off effects where order does not matter (sounds, particles), or data
  with its own numbering.
- Keep frequent messages under `mtu - 29` bytes (1171 by default): they then never fragment.
- **With TCP or alone**: `std.rudp` carries everything a game needs on its own. A game may
  still keep TCP (or HTTP) next to it for login, downloads and web services: put
  `rudp_socket(h)` into the same `poll` set. Do not send real-time state over TCP: one lost
  segment holds up everything behind it (table below).

## How it compares with TCP

`bench/net/rudp_vs_tcp.marv`: the server sends a 400..1200-byte snapshot 20 times a second
(the client a 40-byte input 30 times a second and both a reliable chat line every second) for
60 s over a link with 30 ms one-way latency plus 0..3 ms jitter and independent loss in each
direction. The measure: for each snapshot, the time until the client holds it or a newer one.
`std.rudp` runs on its in-memory network with the link simulator (sequenced channel, serviced
every millisecond); **TCP is a model** on the same link (losing packets of kernel TCP needs
root): segments of at most 1200 bytes written at once, an ack per segment, fast retransmit on
three duplicate acks, a tail-loss probe after 2 RTT and an RTO of max(200 ms, srtt + 4 rttvar)
with back-off, the Linux minimum. Delays in ms:

| transport | loss | p50 | p95 | p99 | max |
|---|---|---|---|---|---|
| std.rudp (sequenced) | 0% | 33.0 | 34.0 | 34.0 | 34.0 |
| TCP (model) | 0% | 32.0 | 33.0 | 33.0 | 33.0 |
| std.rudp (sequenced) | 2% | 33.0 | 34.0 | 83.0 | 132.0 |
| TCP (model) | 2% | 32.0 | 147.0 | 246.0 | 347.0 |
| std.rudp (sequenced) | 5% | 33.0 | 82.0 | 84.0 | 132.0 |
| TCP (model) | 5% | 33.0 | 245.0 | 345.0 | 547.0 |

(The extra millisecond of `std.rudp` without loss is the service interval: a message goes out
with the next service.) With loss, a sequenced stream is only ever one or two snapshot
intervals behind; TCP's head-of-line blocking holds every later snapshot until the lost
segment has been resent.

## Wire format

All numbers are big-endian. Every datagram starts with a type byte.

**Handshake.** Each handshake datagram begins with 15 bytes: type (1), protocol id
`0x4D525544` "MRUD" (4), protocol version `RUDP_VERSION` = 1 (2), the client's random salt (8).

| Type | Datagram | After the 15 bytes |
|---|---|---|
| `0x80` CONNECT | client → server | MTU (2), channels (1); zero-padded to 64 bytes |
| `0x81` CHALLENGE | server → client, 31 bytes | cookie (16) |
| `0x82` RESPONSE | client → server | cookie (16), MTU (2), channels (1), connect data (4), max reliable message (4), max unreliable message (4), first sequence number (4); zero-padded to 64 bytes |
| `0x83` ACCEPT | server → client, 38 bytes | connection id (8), MTU used (2), channels used (1), max reliable (4), max unreliable (4), first sequence number (4) |
| `0x84` REJECT | server → client, 16 bytes | reason (1): 1 full, 2 version, 3 configuration |

The cookie is the first 16 bytes of HMAC-SHA256(secret, address bytes (16) | IPv6 flag (1) |
port (2) | scope (4) | salt (8)); the server keeps no state for it and accepts the current or
the previous secret, which rotates every `cookie_ms`. Requests shorter than 64 bytes are
ignored, so no answer before the address is proven is larger than the request (no
amplification), and a spoofed source address never gets a peer allocated. The server makes the
peer on a valid RESPONSE (answering a repeated one with the same ACCEPT); the client resends
CONNECT / RESPONSE after 250, 500, 1000, 1000, ... ms.

**DATA** (`0x10`; `0x11` when the ack fields are valid), a 23-byte header, then frames:

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | type |
| 1 | 8 | connection id (random, from the server, never 0) |
| 9 | 4 | packet number (+1 per datagram, wraps) |
| 13 | 4 | ack: the newest packet number received |
| 17 | 4 | ack bits: bit i set = packet ack - 1 - i received |
| 21 | 2 | ack delay: how long the newest was held, in 100 µs |

| Frame | Layout after the type byte | |
|---|---|---|
| `1` PING | (nothing) | keep-alive |
| `2` ACK | channel (1), next (2), n (1, 0..32), mask (n) | reliable fragments before `next` all arrived; mask bit i (byte i/8, least significant bit first) = fragment next + 1 + i arrived |
| `3` RELIABLE | channel (1), number (2), length (2), data | one-fragment message |
| `4` RELIABLE FRAGMENT | channel (1), number (2), index (2), count (2), total length (4), length (2), data | the fragments of a message have consecutive numbers |
| `5` UNRELIABLE | channel (1), length (2), data | |
| `6` UNRELIABLE FRAGMENT | channel (1), message id (2), index (2), count (2), total (4), length (2), data | count <= 64 |
| `7` SEQUENCED | channel (1), number (2), length (2), data | |
| `8` SEQUENCED FRAGMENT | channel (1), number (2), index (2), count (2), total (4), length (2), data | count <= 64 |
| `9` DISCONNECT | code (4) | |

A message of up to `mtu - 29` bytes goes in one frame, a larger one in fragments of `mtu - 37`
bytes. A datagram whose frames carry anything but ACKs asks for an acknowledgement, which
goes out with the next flush (at once after 16 such datagrams).

## Protocol

- **Validation.** A datagram is checked completely (header, every frame's length, channel,
  index and count, totals against the limits, the ack against packets actually sent) before
  anything in it is used; a bad one is dropped whole and counted in `stats.invalid`. Packet
  numbers older than the newest 1024 or already seen are dropped (duplicates, replays).
  Fragments that do not fit together end the connection (`RudpViolation`).
- **Reliability.** Each channel numbers its reliable fragments (16 bits, compared with
  wraparound) and keeps at most 256 in flight; the receiver keeps out-of-order fragments within
  that window and acknowledges cumulatively plus selectively. A fragment is resent after the
  retransmission timeout (RFC 6298: srtt + 4 rttvar + the peer's usual ack delay, bounded by
  `min_rto_ms` / `max_rto_ms`), doubled for every resend, or at once when three later
  fragments of its channel were acknowledged and it is overdue (fast retransmit).
- **RTT** comes from the packet acknowledgements (minus the reported ack delay). Packet numbers
  are never reused, a resent fragment travels in a new packet, so no sample is ambiguous
  (Karn's rule holds by construction).
- **Loss and congestion.** A packet is lost when three later ones were acknowledged and it is
  overdue by a quarter round trip, when the ack field moves past it, or after two
  retransmission timeouts. Packets taken for lost that are acknowledged later restore the
  count and widen the reordering window. The congestion window (bytes in flight; slow start
  from 10 datagrams, then about one datagram per round trip, down to 70% once per round trip
  on loss, at least 4 datagrams) and `bandwidth` limit what is sent; reliable fragments may
  use 3/4 of the window, the rest stays for unreliable and sequenced messages.
- **Keep-alive and time-outs.** A ping goes out after `ping_ms` without other data; a peer
  silent for `timeout_ms`, or with a reliable fragment unacknowledged that long, is gone.
- **Address changes.** A valid datagram with a known connection id, newer than everything
  received, from a new address moves the connection there (NAT rebinding).

## Security

- **No encryption, no authentication of the data of its own.** The connection id (64 random
  bits) keeps off-path attackers out; anyone who sees the traffic can read it, forge
  acknowledgements (so a reliable message may then never arrive) or end the connection. With
  a [transform](#transform-encryption-below-the-headers) that authenticates every datagram
  none of this is possible, and a datagram that does not verify reaches nothing. Without
  one, use it for game traffic, not for secrets (`std.net` has no TLS either).
- **Spoofing and amplification:** see the handshake; a server spends one HMAC per CONNECT
  and allocates nothing for it.
- **Memory:** bounded per peer (`max_recv_buffer`, `max_send_queue`) and per host
  (`max_memory`); hostile datagrams cannot make it grow beyond that (tested with millions of
  random and mutated datagrams under `MARVIN_CHECK_MEMORY=1`: `tests/driver/rudp_fuzz_memcheck.sh`).
- A host is used by one thread at a time.

## Limits

IPv4 and IPv6 (one family per host: bind `any6` for IPv6). No path-MTU discovery (keep the
default 1200 bytes across the internet). No encryption of its own (the transform is the
program's), no compression, no NAT traversal. The
congestion control is loss-based (it backs off under random loss too, to 70% per round trip
with loss). Over real internet paths it has been exercised only through the simulator.
