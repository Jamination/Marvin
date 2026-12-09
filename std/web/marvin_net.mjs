// The JavaScript side of std.net for --target wasm (std/net_web.marv): a TCP connection is a
// WebSocket whose binary messages are taken as a stream of bytes. Written next to a program
// that uses std.net; runs in a page, in a worker and under Node.js (which has WebSocket from
// version 22).
//
// A socket's state: 0 new, 1 connecting, 2 open, 3 closed. Errors are Linux numbers.
let memory = null;
const socks = [null];
const names = [null];

export function __marvin_init(m) {
  memory = m.memory;
}

const bytes = (p, n) => new Uint8Array(memory.buffer, p, n);

export function mn_socket() {
  if (typeof WebSocket === "undefined") return -97;
  let fd = socks.indexOf(null, 1);
  if (fd < 0) fd = socks.length;
  socks[fd] = { ws: null, state: 0, queue: [], offset: 0, error: 0 };
  return fd;
}

// the host of a sockaddr (Linux layout): a name for an address of resolve(), else the address
function host(sa) {
  const b = bytes(sa, 28);
  if (b[0] === 2) {
    if (b[4] >= 240) {
      const name = names[((b[4] & 15) << 24) | (b[5] << 16) | (b[6] << 8) | b[7]];
      if (name) return name;
    }
    return `${b[4]}.${b[5]}.${b[6]}.${b[7]}`;
  }
  const groups = [];
  for (let i = 0; i < 8; i++) groups.push(((b[8 + 2 * i] << 8) | b[9 + 2 * i]).toString(16));
  return `[${groups.join(":")}]`;
}

export function mn_connect(fd, sa) {
  const s = socks[fd];
  if (!s || s.state !== 0) return -9;
  const b = bytes(sa, 4);
  const port = (b[2] << 8) | b[3];
  const secure = typeof location !== "undefined" && location.protocol === "https:";
  try {
    s.ws = new WebSocket(`${secure ? "wss" : "ws"}://${host(sa)}:${port}/`);
  } catch {
    s.error = 111;
    s.state = 3;
    return -111;
  }
  s.state = 1;
  s.ws.binaryType = "arraybuffer";
  s.ws.onopen = () => {
    s.state = 2;
  };
  s.ws.onmessage = (e) => {
    s.queue.push(typeof e.data === "string" ? new TextEncoder().encode(e.data) : new Uint8Array(e.data));
  };
  s.ws.onerror = () => {
    if (s.state === 1) s.error = 111;
  };
  s.ws.onclose = () => {
    if (s.state === 1 && !s.error) s.error = 111;
    s.state = 3;
  };
  return -115;
}

export function mn_error(fd) {
  const s = socks[fd];
  return s ? s.error : 9;
}

export function mn_send(fd, p, n) {
  const s = socks[fd];
  if (!s) return -9;
  if (s.state === 1) return -11;
  if (s.state !== 2) return s.error ? -s.error : -32;
  s.ws.send(bytes(p, n).slice());
  return n;
}

export function mn_recv(fd, p, n) {
  const s = socks[fd];
  if (!s) return -9;
  let done = 0;
  const out = bytes(p, n);
  while (done < n && s.queue.length) {
    const c = s.queue[0];
    const k = Math.min(n - done, c.length - s.offset);
    out.set(c.subarray(s.offset, s.offset + k), done);
    done += k;
    s.offset += k;
    if (s.offset === c.length) {
      s.queue.shift();
      s.offset = 0;
    }
  }
  if (done) return done;
  if (s.state === 3) return s.error ? -s.error : 0;
  return s.state === 2 ? -11 : -107;
}

// POLL_READ 1, POLL_WRITE 2, POLL_ERROR 4 of what would not block now
export function mn_ready(fd) {
  const s = socks[fd];
  if (!s) return 4;
  let r = 0;
  if (s.queue.length || s.state === 3) r |= 1;
  if (s.state >= 2) r |= 2;
  if (s.error) r |= 4;
  return r;
}

export function mn_close(fd) {
  const s = socks[fd];
  if (!s) return -9;
  if (s.ws) {
    s.ws.onopen = s.ws.onmessage = s.ws.onerror = s.ws.onclose = null;
    try {
      s.ws.close();
    } catch {}
  }
  socks[fd] = null;
  return 0;
}

// the number that stands for a host name in the addresses of resolve()
export function mn_name(p, n) {
  const name = new TextDecoder().decode(bytes(p, n).slice());
  let k = names.indexOf(name);
  if (k < 0) k = names.push(name) - 1;
  return k;
}

export function mn_random(out) {
  const v = new Uint8Array(8);
  globalThis.crypto.getRandomValues(v);
  bytes(out, 8).set(v);
}
