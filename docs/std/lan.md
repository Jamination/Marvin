# std.lan

Small UDP helpers for a game loop. The application controls the socket, its
polling budget and the decision to connect. See [the loopback example and
tests](../../tests/std/lan.marv). For retransmission and reliable delivery
use [std.rudp](rudp.md).

## Local addresses

`std.net` provides `route_addr(destination)` and `local_ipv4()`. Both return
`(Addr, bool)` with a zero port on success. They use a temporary UDP socket
without sending data. The latter asks for the IPv4 route to 192.0.2.1.
On multihomed machines or VPNs, pass a specific destination to get the
address selected for that network. These functions cannot determine a
public address behind NAT.

## Discovery

1. Bind an IPv4 UDP client socket to `any4(0)` and make it nonblocking.
   On an explicit search, choose a fresh 32-bit nonce. Call
   `lan_broadcast(socket, port, service, nonce)` once. For loopback or
   a known destination use `lan_query(socket, address, service, nonce)`.
2. On the game server's socket, pass a received request to
   `lan_answer(socket, sender, data, service)`. It replies only to a
   version-one request for that service. Requests and replies each use
   four little-endian i32 words for type, version, service and nonce.
3. On the client, check the sender's port and call
   `lan_reply(data, service, nonce)`. Offer the source address to the
   user. Read into a buffer larger than 16 bytes to detect oversize packets.
   Stop polling after a short timeout and close the search socket.

The limited broadcast stays on the local network. Wi-Fi isolation, firewalls
and VPNs may block it. Keep manual address entry available. The nonce matches
a reply to a request. It provides no authentication. Rate-limit requests and
use a trusted network.

## Packets and sessions

`encode_i32_le(bytes, values)` and `decode_i32_le(bytes, values)` convert
between byte slices and signed 32-bit words without depending on struct
layout. Use nonoverlapping buffers. Both return false without writing if the
byte length differs from four times the word count.

Call `lan_slot(peers, address)` to find a matching active endpoint, the
first free slot or -1 when full. Check the payload before reserving a slot.
`lan_accept(&peers[i], address, sequence, now)` records a nonnegative sequence
and time. It rejects foreign endpoints and repeated or older sequence numbers
without refreshing the timeout. Use increasing sequence numbers and reset
the slot on disconnect. `lan_expire(&peers[i], now, timeout)` clears the
slot once the elapsed time exceeds the timeout. Use one monotonic time unit
for both arguments. `same_endpoint(a, b)` compares address family, IP, port
and interface scope.
