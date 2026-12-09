// The loader of a Marvin program built with `marvin build --target wasm`: instantiates the
// module next to this file and provides the functions its run-time library imports (module
// "marvin"). Written by the compiler next to the module; the same file for every program.
//
//   node prog.mjs [arguments]        runs the program (the exit status is the program's)
//   import { run } from "./prog.mjs" in a page or another module:
//       const status = await run({ args: [...], env: {...}, stdout: (text) => ..., stderr: ...,
//                                  imports: { lib: { f(...) {...} } } })
//
// `imports` holds the functions of the program's `extern "lib" fn f(...)` declarations, by
// library name; a library whose name ends in .js or .mjs is imported as that JavaScript module
// (relative to this file) when `imports` does not have it. A function gets pointers as numbers:
// offsets into the module's memory. A library that exports `__marvin_init` has it called once
// per instance with `{ memory, table }` (the module's memory and its table of functions).
//
// Under Node.js files are the host's files, standard input and output its own. In a browser
// there are no files (every file operation fails with ENOENT or EROFS), and output goes line
// by line to console.log / console.error unless `stdout` / `stderr` are given.

const WASM_FILE = "__WASM_FILE__";
const NODE = typeof process !== "undefined" && !!(process.versions && process.versions.node);
const fs = NODE ? await import("node:fs") : null;
const os = NODE ? await import("node:os") : null;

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

// one instance of the module: `host` is shared by the instances of a run
function instantiate(module, host) {
  let memory = null;
  let table = null;
  let bytes = null;
  const u8 = () => (bytes && bytes.buffer === memory.buffer ? bytes : (bytes = new Uint8Array(memory.buffer)));
  const decoder = new TextDecoder();
  const encoder = new TextEncoder();
  const text = (p, n) => decoder.decode(u8().subarray(p, p + n));
  const cstr = (p) => {
    const m = u8();
    let e = p;
    while (m[e] !== 0) e++;
    return decoder.decode(m.subarray(p, e));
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
      const data = u8().subarray(p, p + n);
      if (fd === 1 || fd === 2) return host.write(fd, data);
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
      const child = instantiate(module, host);
      return child.call(start, BigInt(f)) === 0 ? 1 : 0;
    },
    // the function that reports a trap as a panic (see fault below)
    __js_on_fault(f) {
      onFault = f;
    },
  };
  let onFault = 0;
  // every other module: the functions the embedder gave for it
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
  for (const name of Object.keys(imports)) {
    if (name !== "marvin" && typeof imports[name].__marvin_init === "function") {
      imports[name].__marvin_init({ memory, table });
    }
  }
  const stackTop = ex.__stack_pointer.value;

  // a trap (the engine's exception) as the panic the other targets report for it: the
  // run-time library writes it, as far as it still can
  function fault(e) {
    const msg = String(e && e.message);
    const kind = /divide by zero|remainder by zero|integer overflow|division by zero|integer divide/i.test(msg) ? 1 : 0;
    if (onFault) {
      try {
        ex.__stack_pointer.value = stackTop;
        table.get(onFault)(BigInt(kind));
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
      if (e instanceof WebAssembly.RuntimeError || e instanceof RangeError) return fault(e);
      throw e;
    }
    return 0;
  }
  return {
    exports: ex,
    memory,
    start: () => finish(() => ex._start(0n)),
    call: (slot, ...a) => finish(() => table.get(slot)(...a)),
  };
}

// Runs the program: resolves to its exit status.
export async function run(options = {}) {
  const module = await compile();
  const lines = { 1: "", 2: "" };
  const decoder = new TextDecoder();
  const sink = { 1: options.stdout, 2: options.stderr };
  const host = {
    args: [WASM_FILE, ...(options.args || [])],
    env: options.env || {},
    cwd: options.cwd || "/",
    cpus: options.cpus || (typeof navigator !== "undefined" && navigator.hardwareConcurrency) || 1,
    imports: { ...(options.imports || {}) },
    write(fd, data) {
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
  };
  // a library named as a JavaScript file (`extern "./glue.mjs" fn f()`) is that module, next
  // to this file, unless options.imports has it
  for (const imp of WebAssembly.Module.imports(module)) {
    if (imp.module !== "marvin" && !host.imports[imp.module] && /\.m?js$/.test(imp.module)) {
      host.imports[imp.module] = await import(new URL(imp.module, import.meta.url));
    }
  }
  const status = instantiate(module, host).start();
  for (const fd of [1, 2]) {
    if (lines[fd]) (fd === 1 ? console.log : console.error)(lines[fd]);
  }
  return status;
}

if (NODE) {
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
    process.exitCode = status;
  }
}
