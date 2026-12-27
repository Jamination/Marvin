// The loader of a Marvin program built with `marvin build --target wasm`: instantiates the
// module next to this file and provides the functions its run-time library imports (module
// "marvin"). Written by the compiler next to the module; the same file for every program.
//
//   node prog.mjs [arguments]        runs the program (the exit status is the program's)
//   import { run } from "./prog.mjs" in a page or another module:
//       const status = await run({ args: [...], env: {...}, stdout: (text) => ..., stderr: ...,
//                                  imports: { lib: { f(...) {...} } },
//                                  files: { "assets/a.bin": fetch("a.bin") }, canvas, threads })
//
// `imports` holds the functions of the program's `extern "lib" fn f(...)` declarations, by
// library name; a library whose name ends in .js or .mjs is imported as that JavaScript module
// (relative to this file) when `imports` does not have it. A function gets pointers as numbers:
// offsets into the module's memory. A library that exports `__marvin_init` has it called once
// per instance with `{ memory, table }` (the module's memory and its table of functions).
//
// Under Node.js files are the host's files, standard input and output its own. In a browser
// the program has a file system in memory (see makeFiles: `files` puts files there, and what
// the program writes under /home is kept by the browser), and output goes line by line to
// console.log / console.error unless `stdout` / `stderr` are given.

const WASM_FILE = "__WASM_FILE__";
const NODE = typeof process !== "undefined" && !!(process.versions && process.versions.node);
const fs = NODE ? await import("node:fs") : null;
const os = NODE ? await import("node:os") : null;
const wt = NODE ? await import("node:worker_threads") : null;

// the end of the program: thrown by `exit`, caught by run()
class Exit {
  constructor(code) {
    this.code = code;
  }
}

// Linux error numbers (the run-time library's) of the host's error codes
const ERRNO = {
  EPERM: 1, ENOENT: 2, EIO: 5, EBADF: 9, EAGAIN: 11, ENOMEM: 12, EACCES: 13, EBUSY: 16,
  EEXIST: 17, EXDEV: 18, ENOTDIR: 20, EISDIR: 21, EINVAL: 22, ENFILE: 23, EMFILE: 24,
  EFBIG: 27, ENOSPC: 28, ESPIPE: 29, EROFS: 30, EPIPE: 32, ENAMETOOLONG: 36, ENOSYS: 38,
  ENOTEMPTY: 39, ELOOP: 40,
};
const errno = (e) => (e && ERRNO[e.code]) || 5;

// (V8 keeps 10 frames of an error's stack unless told otherwise)
Error.stackTraceLimit = Infinity;

const sleepCell = typeof SharedArrayBuffer !== "undefined" ? new Int32Array(new SharedArrayBuffer(4)) : null;
function sleep(ms) {
  if (ms <= 0) return;
  try {
    Atomics.wait(sleepCell, 0, 0, ms);
  } catch {
    // (the main thread of a page may not wait: it spins)
    const end = performance.now() + ms;
    while (performance.now() < end);
  }
}

let compiled = null;
async function compile() {
  if (compiled) return compiled;
  const url = new URL(WASM_FILE, import.meta.url);
  if (NODE) {
    compiled = new WebAssembly.Module(fs.readFileSync(url));
  } else {
    compiled = await WebAssembly.compileStreaming(fetch(url));
  }
  return compiled;
}

// what the compiler wrote for the loader (the custom section "marvin"): threads, pages
function facts(module) {
  const out = { threads: 0, pages: 0 };
  for (const sec of WebAssembly.Module.customSections(module, "marvin")) {
    for (const part of new TextDecoder().decode(sec).split(" ")) {
      const [k, v] = part.split("=");
      out[k] = Number(v);
    }
  }
  return out;
}

// one instance of the module: `host` is shared by the instances of a thread. `shared`: the
// memory of a program with threads (else the module has its own); `first`: this instance
// copies the data into it.
function instantiate(module, host, shared = null, first = true) {
  let memory = shared;
  let table = null;
  let bytes = null;
  const u8 = () => (bytes && bytes.buffer === memory.buffer ? bytes : (bytes = new Uint8Array(memory.buffer)));
  const decoder = new TextDecoder();
  const encoder = new TextEncoder();
  // (a decoder does not read shared memory: a copy then)
  const text = (p, n) => decoder.decode(shared ? u8().slice(p, p + n) : u8().subarray(p, p + n));
  const cstr = (p) => {
    const m = u8();
    let e = p;
    while (m[e] !== 0) e++;
    return text(p, e - p);
  };
  // writes the bytes of `data` at p if they fit in cap; their number
  const put = (data, p, cap) => {
    if (data.length <= cap) u8().set(data, p);
    return data.length;
  };
  const i64s = (p, values) => {
    const view = new DataView(memory.buffer);
    values.forEach((x, k) => view.setBigInt64(p + 8 * k, BigInt(x), true));
  };
  const file = (f) => (...a) => {
    if (!fs) return -2;
    try {
      return f(...a);
    } catch (e) {
      return -errno(e);
    }
  };
  const marvin = {
    __js_exit(code) {
      throw new Exit(code);
    },
    __js_write(fd, p, n) {
      const data = shared ? u8().slice(p, p + n) : u8().subarray(p, p + n);
      if (fd === 1 || fd === 2) return host.write(fd, data);
      if (host.files) return marvin.__js_file_write(fd, p, n);
      if (!fs) return 9;
      let done = 0;
      try {
        while (done < n) done += fs.writeSync(fd, data, done, n - done);
      } catch (e) {
        return errno(e);
      }
      return 0;
    },
    __js_read(fd, p, n) {
      if (!fs) return 0;
      for (;;) {
        try {
          return fs.readSync(fd, u8(), p, n, null);
        } catch (e) {
          if (e.code === "EOF") return 0;
          if (e.code !== "EAGAIN") return -errno(e);
          sleep(1);
        }
      }
    },
    __js_open: file((path, how, perm) => fs.openSync(cstr(path), ["r", "w", "a", "wx"][how] || "r", perm)),
    __js_close: file((fd) => (fs.closeSync(fd), 0)),
    __js_fstat: file((fd, out) => {
      const st = fs.fstatSync(fd);
      i64s(out, [st.size, st.isFile() ? 1 : 0]);
      return 0;
    }),
    __js_stat: file((path, follow, out) => {
      const st = (follow ? fs.statSync : fs.lstatSync)(cstr(path), { bigint: true });
      const kind = st.isFile() ? 1 : st.isDirectory() ? 2 : st.isSymbolicLink() ? 3 : 0;
      i64s(out, [kind, st.size, st.mtimeNs, st.mode & 0o7777n, st.dev]);
      return 0;
    }),
    __js_remove: file((path, dir) => ((dir ? fs.rmdirSync : fs.unlinkSync)(cstr(path)), 0)),
    __js_mkdir: file((path, perm) => (fs.mkdirSync(cstr(path), { mode: perm }), 0)),
    __js_rename: file((from, to) => (fs.renameSync(cstr(from), cstr(to)), 0)),
    __js_list_dir: file((path, p, cap) => {
      const names = fs.readdirSync(cstr(path)).map((s) => s + "\0").join("");
      return put(encoder.encode(names), p, cap);
    }),
    __js_pwrite: file((fd, p, n, off) => {
      let done = 0;
      while (done < n) done += fs.writeSync(fd, u8(), p + done, n - done, off + done);
      return 0;
    }),
    __js_fsync: file((fd) => (fs.fsyncSync(fd), 0)),
    __js_chmod: file((path, mode) => (fs.chmodSync(cstr(path), mode), 0)),
    __js_set_mtime: file((path, ms) => {
      const st = fs.statSync(cstr(path));
      fs.utimesSync(cstr(path), st.atimeMs / 1000, ms / 1000);
      return 0;
    }),
    __js_clock: () => performance.now(),
    __js_time: () => Date.now(),
    __js_sleep: sleep,
    __js_args: (p, cap) => put(encoder.encode(host.args.map((s) => s + "\0").join("")), p, cap),
    __js_env(name, n, p, cap) {
      const value = host.env[text(name, n)];
      return value === undefined ? -1 : put(encoder.encode(value), p, cap);
    },
    __js_cwd: (p, cap) => put(encoder.encode(host.cwd), p, cap),
    __js_cpus: () => host.cpus,
    // std.window run_frames: the program's stack is given up (it never returns to it), and the
    // host calls f(ctx) once per frame from now on (see `frames`)
    __js_frames(f, ctx) {
      throw { marvinFrames: { f, ctx } };
    },
    // std.crypto: random bytes of the host (0, or 1 if it has none)
    __js_random(p, n) {
      if (!globalThis.crypto) return 1;
      const data = new Uint8Array(n);
      globalThis.crypto.getRandomValues(data);
      u8().set(data, p);
      return 0;
    },
    // a test block in an instance of its own: `start` (a function of the module) calls it
    __js_test(start, f) {
      if (!shared) return instantiate(module, host).call(start, BigInt(f)) === 0 ? 1 : 0;
      // (a program with threads: a memory and workers of its own, given up afterwards)
      const mem = new WebAssembly.Memory({ initial: host.pages, maximum: 65536, shared: true });
      const id = `${host.pool}/${host.children++}`;
      const child = instantiate(module, { ...host, pool: id, children: 0 }, mem);
      const status = child.call(start, BigInt(f));
      host.post({ t: "drop", pool: id });
      return status === 0 ? 1 : 0;
    },
    // one more worker for the threads of this memory: 0, or -1 if there are as many as may be
    __js_thread_grow() {
      const pool = Number(ex.__thread_pool.value);
      const i32 = new Int32Array(memory.buffer);
      // (one that was asked for and is not there yet will do: the caller waits for it)
      const asked = Atomics.load(i32, (pool + 8) >> 2);
      for (let k = 1; k <= asked; k++) {
        if (Atomics.load(i32, (pool + 64 * k) >> 2) === 0) return 0;
      }
      const n = Atomics.add(i32, (pool + 8) >> 2, 1);
      if (n >= host.maxThreads) {
        Atomics.sub(i32, (pool + 8) >> 2, 1);
        return -1;
      }
      host.post({ t: "grow", pool: host.pool, memory, index: n + 1 });
      return 0;
    },
    // the function that reports a trap as a panic (see fault below), and where the frames of
    // a stack go; with threads, the other instances find both in the table of the workers
    __js_on_fault(f, frames, cap) {
      onFault = [f, frames, cap];
      if (shared) {
        const pool = Number(ex.__thread_pool.value);
        new Int32Array(memory.buffer).set(onFault, (pool + 16) >> 2);
      }
    },
    // the frames of the callers of the function that asks, innermost first: their number
    __js_backtrace(frames, cap) {
      return putFrames(new Error().stack, frames, cap, 2, false);
    },
  };
  let onFault = null;
  // Writes the frames of the module in a stack text as offsets in its file, innermost first,
  // without the first `skip`; a return address is one past its call (the walk looks up the
  // byte before it), the first frame of a trap is the instruction itself.
  const putFrames = (stack, frames, cap, skip, trap) => {
    const out = [];
    for (const m of String(stack).matchAll(/wasm-function\[\d+\]:0x([0-9a-fA-F]+)/g)) {
      out.push(parseInt(m[1], 16));
    }
    // (a stack deeper than the room: its innermost and its outermost frames)
    let list = out.slice(skip);
    if (list.length > cap) list = [...list.slice(0, cap >> 1), ...list.slice(list.length - (cap >> 1))];
    const view = new DataView(memory.buffer);
    list.forEach((x, k) => view.setBigInt64(frames + 8 * k, BigInt(trap && k === 0 ? x : x + 1), true));
    view.setBigInt64(frames + 8 * list.length, 0n, true);
    return list.length;
  };
  // every other module: the functions the embedder gave for it
  if (host.files) Object.assign(marvin, host.files.imports(u8, cstr, i64s, put));
  if (shared) marvin.memory = shared;
  const imports = { marvin };
  for (const imp of WebAssembly.Module.imports(module)) {
    if (imp.module === "marvin") continue;
    const lib = host.imports[imp.module];
    if (!lib || typeof lib[imp.name] !== "function") {
      throw new Error(`the program imports \`${imp.name}\` from "${imp.module}", which run() was not given (options.imports)`);
    }
    imports[imp.module] = lib;
  }
  const instance = new WebAssembly.Instance(module, imports);
  const ex = instance.exports;
  memory = ex.memory;
  table = ex.__indirect_function_table;
  if (shared && first) ex.__init_memory();
  for (const name of Object.keys(imports)) {
    if (name !== "marvin" && typeof imports[name].__marvin_init === "function") {
      imports[name].__marvin_init({ memory, table, shared: !!shared });
    }
  }
  const self_ = { exports: ex, memory, stackTop: ex.__stack_pointer.value };

  // a trap (the engine's exception) as the panic the other targets report for it: the
  // run-time library writes it, as far as it still can
  function fault(e) {
    const msg = String(e && e.message);
    const kind = /divide by zero|remainder by zero|integer overflow|division by zero|integer divide/i.test(msg) ? 1 : 0;
    if (!onFault && shared) {
      const pool = Number(ex.__thread_pool.value);
      const h = new Int32Array(memory.buffer).subarray((pool + 16) >> 2, ((pool + 16) >> 2) + 3);
      if (h[0]) onFault = [h[0], h[1], h[2]];
    }
    if (onFault) {
      try {
        ex.__stack_pointer.value = self_.stackTop;
        putFrames(e && e.stack, onFault[1], onFault[2], 0, true);
        table.get(onFault[0])(BigInt(kind));
      } catch (e2) {
        if (e2 instanceof Exit) return e2.code;
      }
    }
    host.write(2, encoder.encode(`panic: ${msg}\n`));
    return 1;
  }
  // runs f (a function of the module) to the end of the program: the exit status
  function finish(f) {
    try {
      f();
    } catch (e) {
      if (e instanceof Exit) return e.code;
      if (e && e.marvinFrames) return e;
      if (e instanceof WebAssembly.RuntimeError || e instanceof RangeError) return fault(e);
      throw e;
    }
    return 0;
  }
  self_.start = () => finish(() => ex._start(0n));
  self_.call = (slot, ...a) => finish(() => table.get(slot)(...a));
  // as call, but null when the function returned (no exit, no trap)
  self_.invoke = (slot, ...a) => {
    let returned = false;
    const status = finish(() => {
      table.get(slot)(...a);
      returned = true;
    });
    return returned ? null : status;
  };
  return self_;
}

// The program until it ends: its start, then (after run_frames) one call per frame of the
// display: requestAnimationFrame where there is one (a page, a worker of a page), else as
// fast as the host's loop turns.
function toEnd(inst, interval) {
  const first = inst.start();
  if (!first || !first.marvinFrames) return Promise.resolve(first);
  const { f, ctx } = first.marvinFrames;
  // (options.frameInterval: a timer of that many milliseconds instead, for a page that is
  // not shown, where the display asks for no frames)
  const raf = globalThis.requestAnimationFrame && !(interval > 0);
  const next = raf ? (g) => globalThis.requestAnimationFrame(g) : (g) => setTimeout(g, interval || 0);
  return new Promise((resolve) => {
    const step = () => {
      const status = inst.invoke(f, BigInt(ctx));
      if (status === null) next(step);
      else resolve(status && status.marvinFrames ? 0 : status);
    };
    next(step);
  });
}

// ---------- files in a page ----------
// A page has no files: the program gets a file system in memory. What is under /home (where
// std.asset's data_dir and config_dir are: HOME is /home) is kept in the browser's IndexedDB
// and is there again at the next visit; `options.files` puts files there before the program
// starts ({ "assets/level1.bin": bytes or text or a fetch() }). It belongs to the program's
// main thread: the other threads of a program have no files.
function makeFiles() {
  const files = new Map(); // path -> { data, size, mtime, mode }
  const dirs = new Set(["/", "/home", "/tmp"]);
  const fds = [null, null, null];
  const norm = (path) => {
    const out = [];
    for (const part of (path.startsWith("/") ? path : "/" + path).split("/")) {
      if (part === "" || part === ".") continue;
      if (part === "..") out.pop();
      else out.push(part);
    }
    return "/" + out.join("/");
  };
  const parent = (path) => path.slice(0, Math.max(path.lastIndexOf("/"), 1)) || "/";
  // ---- IndexedDB: what is under /home ----
  let db = null;
  const dirty = new Set();
  let flushing = false;
  const kept = (path) => path === "/home" || path.startsWith("/home/");
  const touch = (path) => {
    if (!db || !kept(path)) return;
    dirty.add(path);
    if (flushing) return;
    flushing = true;
    setTimeout(() => {
      flushing = false;
      const tx = db.transaction("files", "readwrite");
      const store = tx.objectStore("files");
      for (const path of dirty) {
        const f = files.get(path);
        if (f) store.put({ data: f.data.slice(0, f.size), mtime: f.mtime, mode: f.mode }, path);
        else if (dirs.has(path)) store.put({ dir: true }, path);
        else store.delete(path);
      }
      dirty.clear();
    }, 0);
  };
  async function load(given) {
    if (typeof indexedDB !== "undefined") {
      try {
        db = await new Promise((resolve, reject) => {
          const open = indexedDB.open("marvin-files", 1);
          open.onupgradeneeded = () => open.result.createObjectStore("files");
          open.onsuccess = () => resolve(open.result);
          open.onerror = () => reject(open.error);
        });
        await new Promise((resolve, reject) => {
          const cursor = db.transaction("files").objectStore("files").openCursor();
          cursor.onsuccess = () => {
            const c = cursor.result;
            if (!c) return resolve();
            if (c.value.dir) dirs.add(c.key);
            else files.set(c.key, { data: c.value.data, size: c.value.data.length, mtime: c.value.mtime, mode: c.value.mode });
            c.continue();
          };
          cursor.onerror = () => reject(cursor.error);
        });
      } catch {
        db = null; // (a private window, or storage is off: the files last as long as the page)
      }
    }
    for (const [name, value] of Object.entries(given || {})) {
      let v = await value;
      if (v && typeof v.arrayBuffer === "function") v = await v.arrayBuffer();
      const data = typeof v === "string" ? new TextEncoder().encode(v) : new Uint8Array(v);
      const path = norm(name);
      for (let d = parent(path); !dirs.has(d); d = parent(d)) dirs.add(d);
      files.set(path, { data, size: data.length, mtime: Date.now(), mode: 0o644 });
    }
  }
  function writeAt(f, src, at) {
    const end = at + src.length;
    if (end > f.data.length) {
      const grown = new Uint8Array(Math.max(end, f.data.length * 2, 256));
      grown.set(f.data.subarray(0, f.size));
      f.data = grown;
    }
    f.data.set(src, at);
    f.size = Math.max(f.size, end);
    f.mtime = Date.now();
  }
  // the functions of the module "marvin" that deal with files (results as in instantiate)
  const imports = (u8, cstr, i64s, put) => ({
    __js_open(pathPtr, how, perm) {
      const path = norm(cstr(pathPtr));
      if (dirs.has(path)) return -21;
      let f = files.get(path);
      if (how === 0) {
        if (!f) return -2;
      } else {
        if (!dirs.has(parent(path))) return -2;
        if (how === 3 && f) return -17;
        if (!f || how === 1 || how === 3) {
          f = { data: new Uint8Array(0), size: 0, mtime: Date.now(), mode: perm & 0o7777 };
          files.set(path, f);
          touch(path);
        }
      }
      let fd = fds.indexOf(null, 3);
      if (fd < 0) fd = fds.length;
      fds[fd] = { path, f, pos: how === 2 ? f.size : 0, how };
      return fd;
    },
    __js_close(fd) {
      if (!fds[fd]) return -9;
      if (fds[fd].how !== 0) touch(fds[fd].path);
      fds[fd] = null;
      return 0;
    },
    __js_read(fd, p, n) {
      const o = fds[fd];
      if (!o) return fd === 0 ? 0 : -9;
      const k = Math.max(0, Math.min(n, o.f.size - o.pos));
      u8().set(o.f.data.subarray(o.pos, o.pos + k), p);
      o.pos += k;
      return k;
    },
    // (standard output and error are the host's: see __js_write in instantiate)
    __js_file_write(fd, p, n) {
      const o = fds[fd];
      if (!o || o.how === 0) return 9;
      if (o.how === 2) o.pos = o.f.size;
      writeAt(o.f, u8().slice(p, p + n), o.pos);
      o.pos += n;
      return 0;
    },
    __js_pwrite(fd, p, n, off) {
      const o = fds[fd];
      if (!o || o.how === 0) return -9;
      writeAt(o.f, u8().slice(p, p + n), off);
      return 0;
    },
    __js_fstat(fd, out) {
      const o = fds[fd];
      if (!o) return -9;
      i64s(out, [o.f.size, 1]);
      return 0;
    },
    __js_stat(pathPtr, follow, out) {
      const path = norm(cstr(pathPtr));
      const f = files.get(path);
      if (f) i64s(out, [1, f.size, Math.round(f.mtime * 1e6), f.mode, 1]);
      else if (dirs.has(path)) i64s(out, [2, 0, 0, 0o755, 1]);
      else return -2;
      return 0;
    },
    __js_remove(pathPtr, dir) {
      const path = norm(cstr(pathPtr));
      if (dir) {
        if (!dirs.has(path)) return files.has(path) ? -20 : -2;
        for (const other of [...files.keys(), ...dirs]) {
          if (other.startsWith(path + "/")) return -39;
        }
        dirs.delete(path);
      } else {
        if (!files.has(path)) return dirs.has(path) ? -21 : -2;
        files.delete(path);
      }
      touch(path);
      return 0;
    },
    __js_mkdir(pathPtr) {
      const path = norm(cstr(pathPtr));
      if (dirs.has(path) || files.has(path)) return -17;
      if (!dirs.has(parent(path))) return -2;
      dirs.add(path);
      touch(path);
      return 0;
    },
    __js_rename(fromPtr, toPtr) {
      const from = norm(cstr(fromPtr));
      const to = norm(cstr(toPtr));
      if (!dirs.has(parent(to))) return -2;
      if (files.has(from)) {
        if (dirs.has(to)) return -21;
        files.set(to, files.get(from));
        files.delete(from);
        for (const o of fds) if (o && o.path === from) o.path = to;
        touch(from);
        touch(to);
        return 0;
      }
      if (!dirs.has(from)) return -2;
      if (files.has(to)) return -20;
      // a directory: with everything in it
      for (const d of [...dirs]) {
        if (d === from || d.startsWith(from + "/")) {
          dirs.delete(d);
          dirs.add(to + d.slice(from.length));
          touch(d);
          touch(to + d.slice(from.length));
        }
      }
      for (const [path, f] of [...files]) {
        if (path.startsWith(from + "/")) {
          files.delete(path);
          files.set(to + path.slice(from.length), f);
          touch(path);
          touch(to + path.slice(from.length));
        }
      }
      return 0;
    },
    __js_list_dir(pathPtr, p, cap) {
      const path = norm(cstr(pathPtr));
      if (!dirs.has(path)) return files.has(path) ? -20 : -2;
      const prefix = path === "/" ? "/" : path + "/";
      const names = [];
      for (const other of [...files.keys(), ...dirs]) {
        if (other !== path && other.startsWith(prefix) && !other.slice(prefix.length).includes("/")) names.push(other.slice(prefix.length));
      }
      return put(new TextEncoder().encode(names.map((s) => s + "\0").join("")), p, cap);
    },
    __js_fsync(fd) {
      if (!fds[fd]) return -9;
      touch(fds[fd].path);
      return 0;
    },
    __js_chmod(pathPtr, mode) {
      const f = files.get(norm(cstr(pathPtr)));
      if (!f) return -2;
      f.mode = mode;
      return 0;
    },
    __js_set_mtime(pathPtr, ms) {
      const f = files.get(norm(cstr(pathPtr)));
      if (!f) return -2;
      f.mtime = ms;
      return 0;
    },
  });
  return { load, imports };
}

// ---------- libraries ----------
// A library (a JavaScript module that a program's `extern` names) may export, besides its
// functions:
//   __marvin_init({ memory, table, shared })   for every instance of the module, before it runs
//   __marvin_page({ options, send, worker })   once, in the page (the thread that called run):
//                                              send(message, transfer) reaches __marvin_message;
//                                              worker: the program's main thread is a worker
//   __marvin_program({ toPage })               once, where the program's main thread runs:
//                                              toPage(message) reaches __marvin_page_message
//   __marvin_message(message), __marvin_page_message(message)
//   __marvin_start()                           awaited before the program starts
// A program without threads runs in the page itself: both sides are then the same module.

// ---------- programs with threads ----------
// The thread that calls run() only supervises: the program's main thread is a worker (it may
// wait, which the main thread of a page may not), and so is every other thread. A worker for
// threads waits at its slot of the program's table of workers (`__wasm_pool` in
// src/prelude_wasm.marv, which describes the slot) and runs what is put there.

function makeWorker(init, transfer, onMessage, onError) {
  if (NODE) {
    const w = new wt.Worker(new URL(import.meta.url), { workerData: { marvin: init }, transferList: transfer });
    w.on("message", onMessage);
    w.on("error", onError);
    return w;
  }
  const w = new Worker(import.meta.url, { type: "module" });
  w.onmessage = (e) => onMessage(e.data);
  w.onerror = (e) => onError(e.error || new Error(e.message));
  w.postMessage({ marvin: init }, transfer);
  return w;
}

const postUp = (m) => (NODE ? wt.parentPort.postMessage(m) : self.postMessage(m));
const forever = () => {
  for (;;) Atomics.wait(sleepCell, 0, 0);
};

// in a worker: the main thread of the program (role "main") or a thread of the pool
async function workerMain(init) {
  const host = makeHost(init.options, postUp, true);
  host.pool = init.pool;
  host.children = 0;
  host.pages = init.pages;
  host.imports = {};
  await loadLibraries(init.module, host);
  if (init.role === "main") {
    const libs = host.imports;
    const onLib = (m) => {
      if (m && m.marvinLib && libs[m.marvinLib] && libs[m.marvinLib].__marvin_message) libs[m.marvinLib].__marvin_message(m.msg);
    };
    if (NODE) wt.parentPort.on("message", onLib);
    else self.onmessage = (e) => onLib(e.data);
    for (const name of Object.keys(libs)) {
      const lib = libs[name];
      if (lib.__marvin_program) lib.__marvin_program({ toPage: (msg) => postUp({ t: "lib", lib: name, msg }) });
    }
    for (const m of init.libMessages || []) onLib(m);
    for (const name of Object.keys(libs)) {
      if (libs[name].__marvin_start) await libs[name].__marvin_start();
    }
    if (!NODE) {
      host.files = makeFiles();
      await host.files.load(init.files);
    }
    const status = await toEnd(instantiate(init.module, host, init.memory, true), init.options.frameInterval);
    postUp({ t: "exit", code: status });
    forever();
  }
  const inst = instantiate(init.module, host, init.memory, false);
  const memory = init.memory;
  const pool = Number(inst.exports.__thread_pool.value);
  const slot = pool + 64 * init.index;
  const idle = () => {
    const i32 = new Int32Array(memory.buffer);
    Atomics.store(i32, slot >> 2, 1);
    Atomics.add(i32, pool >> 2, 1);
    Atomics.notify(i32, pool >> 2);
  };
  idle();
  for (;;) {
    let i32 = new Int32Array(memory.buffer);
    for (;;) {
      const state = Atomics.load(i32, slot >> 2);
      if (state === 3) break;
      Atomics.wait(i32, slot >> 2, state);
    }
    const job = new BigInt64Array(memory.buffer, slot, 8);
    const entry = Number(job[1]);
    const arg = job[2];
    const tid = Number(job[6]);
    inst.exports.__stack_pointer.value = job[3];
    inst.exports.__stack_limit.value = job[4];
    inst.exports.__tls_base.value = job[5];
    inst.stackTop = job[3];
    Atomics.store(i32, slot >> 2, 4);
    const status = inst.invoke(entry, arg);
    if (status !== null) {
      // the thread ended the program
      postUp({ t: "exit", code: status });
      forever();
    }
    i32 = new Int32Array(memory.buffer);
    Atomics.store(i32, tid >> 2, 0);
    Atomics.notify(i32, tid >> 2);
    idle();
  }
}

// the supervisor of a program with threads: resolves to the exit status
function supervise(module, info, options, libs, files) {
  return new Promise((resolve) => {
    const memory = new WebAssembly.Memory({ initial: info.pages, maximum: 65536, shared: true });
    const workers = new Map(); // by pool: the workers of a memory
    const host = makeHost(options, null, false);
    let done = false;
    // the page side of the libraries: what they send before the main thread runs goes with
    // its start, the rest as messages
    let mainWorker = null;
    const early = [];
    const transfers = [];
    for (const name of Object.keys(libs)) {
      if (!libs[name].__marvin_page) continue;
      libs[name].__marvin_page({
        options,
        worker: true,
        send(msg, transfer = []) {
          const m = { marvinLib: name, msg };
          if (mainWorker) mainWorker.postMessage(m, transfer);
          else {
            early.push(m);
            transfers.push(...transfer);
          }
        },
      });
    }
    const end = (code) => {
      if (done) return;
      done = true;
      host.flush();
      // (the workers are gone before the program counts as ended: a process that exits while
      // some are still starting can hang)
      const all = [];
      for (const list of workers.values()) for (const w of list) all.push(w.terminate());
      const gone = Promise.all(all.map((p) => Promise.resolve(p).catch(() => {})));
      Promise.race([gone, new Promise((r) => setTimeout(r, 3000))]).then(() => resolve(code));
    };
    const start = (init, pool, transfer = []) => {
      const w = makeWorker({ ...init, module, pages: info.pages, options: host.plain }, transfer, onMessage, (e) => {
        host.write(2, new TextEncoder().encode(`marvin loader: a worker failed: ${(e && e.stack) || e}\n`));
        end(1);
      });
      if (!workers.has(pool)) workers.set(pool, []);
      workers.get(pool).push(w);
      return w;
    };
    function onMessage(m) {
      if (m.t === "exit") end(m.code);
      else if (m.t === "out") host.write(m.fd, m.data);
      else if (m.t === "lib") {
        if (libs[m.lib] && libs[m.lib].__marvin_page_message) libs[m.lib].__marvin_page_message(m.msg);
      }
      else if (m.t === "grow") start({ role: "thread", memory: m.memory, index: m.index, pool: m.pool }, m.pool);
      else if (m.t === "drop") {
        for (const w of workers.get(m.pool) || []) w.terminate();
        workers.delete(m.pool);
      }
    }
    mainWorker = start({ role: "main", memory, pool: "0", libMessages: early, files }, "0", transfers);
  });
}

// the JavaScript modules a program names as libraries (`extern "./glue.mjs" fn f()`): next to
// this file, unless the embedder gave the library
async function loadLibraries(module, host) {
  for (const imp of WebAssembly.Module.imports(module)) {
    if (imp.module !== "marvin" && !host.imports[imp.module] && /\.m?js$/.test(imp.module)) {
      host.imports[imp.module] = await import(new URL(imp.module, import.meta.url));
    }
  }
}

// What the instances of a thread share. `post`: in a worker, how it reaches the supervisor;
// `remote`: output goes there (a worker of a page, or one whose embedder takes the output).
function makeHost(options, post, inWorker) {
  const lines = { 1: "", 2: "" };
  const decoder = new TextDecoder();
  const sink = { 1: options.stdout, 2: options.stderr };
  const remote = inWorker && (!NODE || options.remoteOut);
  const host = {
    args: [WASM_FILE, ...(options.args || [])],
    env: options.env || (NODE ? {} : { HOME: "/home" }),
    cwd: options.cwd || "/",
    cpus: options.cpus || (typeof navigator !== "undefined" && navigator.hardwareConcurrency) || 1,
    maxThreads: options.threads || 64,
    imports: { ...(options.imports || {}) },
    post,
    // what a worker is given of the options (functions cannot be sent)
    plain: {
      args: options.args || [],
      env: options.env,
      cwd: options.cwd,
      cpus: options.cpus,
      threads: options.threads,
      frameInterval: options.frameInterval,
      remoteOut: !!(options.stdout || options.stderr),
    },
    write(fd, data) {
      if (remote) {
        post({ t: "out", fd, data: data.slice() });
        return 0;
      }
      if (sink[fd]) {
        sink[fd](decoder.decode(data));
        return 0;
      }
      if (NODE) {
        let done = 0;
        while (done < data.length) {
          try {
            done += fs.writeSync(fd, data, done, data.length - done);
          } catch (e) {
            if (e.code !== "EAGAIN") return errno(e);
            sleep(1);
          }
        }
        return 0;
      }
      // a console writes lines
      lines[fd] += decoder.decode(data);
      for (;;) {
        const nl = lines[fd].indexOf("\n");
        if (nl < 0) break;
        (fd === 1 ? console.log : console.error)(lines[fd].slice(0, nl));
        lines[fd] = lines[fd].slice(nl + 1);
      }
      return 0;
    },
    flush() {
      for (const fd of [1, 2]) {
        if (lines[fd]) (fd === 1 ? console.log : console.error)(lines[fd]);
        lines[fd] = "";
      }
    },
  };
  return host;
}

// Runs the program: resolves to its exit status.
export async function run(options = {}) {
  const module = await compile();
  const info = facts(module);
  if (info.threads) {
    if (typeof SharedArrayBuffer === "undefined") {
      throw new Error("the program starts threads, which need shared memory: the page must be cross-origin isolated (the headers Cross-Origin-Opener-Policy: same-origin and Cross-Origin-Embedder-Policy: require-corp)");
    }
    const page = { imports: { ...(options.imports || {}) } };
    await loadLibraries(module, page);
    // (the files of options.files, fetched here: the worker gets their bytes)
    const files = {};
    for (const [name, value] of Object.entries(options.files || {})) {
      let v = await value;
      if (v && typeof v.arrayBuffer === "function") v = await v.arrayBuffer();
      files[name] = typeof v === "string" ? v : new Uint8Array(v);
    }
    return supervise(module, info, options, page.imports, files);
  }
  const host = makeHost(options, null, false);
  await loadLibraries(module, host);
  // (the page and the program are one thread: a library's two sides talk directly)
  const libs = host.imports;
  for (const name of Object.keys(libs)) {
    const lib = libs[name];
    if (lib.__marvin_program) lib.__marvin_program({ toPage: (msg) => lib.__marvin_page_message && lib.__marvin_page_message(msg) });
    if (lib.__marvin_page) lib.__marvin_page({ options, send: (msg) => lib.__marvin_message && lib.__marvin_message(msg) });
  }
  for (const name of Object.keys(libs)) {
    if (libs[name].__marvin_start) await libs[name].__marvin_start();
  }
  if (!NODE) {
    host.files = makeFiles();
    await host.files.load(options.files);
  }
  const status = await toEnd(instantiate(module, host), options.frameInterval);
  host.flush();
  return status;
}

if (NODE && !wt.isMainThread) {
  if (wt.workerData && wt.workerData.marvin) await workerMain(wt.workerData.marvin);
} else if (!NODE && typeof WorkerGlobalScope !== "undefined" && self instanceof WorkerGlobalScope) {
  self.onmessage = (e) => {
    if (e.data && e.data.marvin) workerMain(e.data.marvin);
  };
} else if (NODE) {
  const url = await import("node:url");
  let main = false;
  try {
    main = fs.realpathSync(process.argv[1]) === fs.realpathSync(url.fileURLToPath(import.meta.url));
  } catch {}
  if (main) {
    const status = await run({
      args: process.argv.slice(2),
      env: process.env,
      cwd: process.cwd(),
      cpus: os.availableParallelism ? os.availableParallelism() : os.cpus().length,
    });
    // (workers of a program with threads may still be ending)
    process.exit(status);
  }
}
