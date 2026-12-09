// The JavaScript side of std.window and std.input for --target wasm (std/window_web.marv,
// std/input_web.marv): one canvas of a page as the program's window. Written next to a program
// that uses std.window; src/wasm/loader.mjs describes the `__marvin_*` exports.
//
// The page side listens to the canvas and the document and sends what happens; the program
// side (the same thread for a program without threads, else the worker of its main thread,
// which gets the canvas as an OffscreenCanvas) keeps the events until the program polls.
// The canvas: `options.canvas` of run(), else the first <canvas> of the page, else a new one.
// Other libraries find it as `globalThis.__marvin_canvas` (std.webgpu).

// ---------- the program side ----------
let memory = null;
let shared = false;
let toPage = () => {};
let canvas = null;
let ctx2d = null;
let scratch = null;
const events = []; // [kind, key, x, y, codepoint, mods, repeat]
const pads = new Map(); // index -> { buttons: [...], axes: [...] }
let padsChanged = true;

export function __marvin_init(m) {
  memory = m.memory;
  shared = m.shared;
}

export function __marvin_program(api) {
  toPage = api.toPage;
}

export function __marvin_message(m) {
  if (m.canvas) {
    canvas = m.canvas;
    globalThis.__marvin_canvas = canvas;
  } else if (m.ev) {
    if (m.ev[0] === 2 && canvas && (canvas.width !== m.ev[2] || canvas.height !== m.ev[3])) {
      // a resize: the drawing size follows (the page cannot set it once the canvas is a
      // worker's)
      canvas.width = m.ev[2];
      canvas.height = m.ev[3];
    }
    if (events.length < 4096) events.push(m.ev);
  } else if (m.pad) {
    if (m.pad.gone) pads.delete(m.pad.index);
    else pads.set(m.pad.index, m.pad);
    padsChanged = true;
  }
}

const text = (p, n) => new TextDecoder().decode(new Uint8Array(memory.buffer).slice(p, p + n));

// opens the window: 1, or 0 where there is no canvas (not in a page)
export function mw_open(title, n, width, height, resizable) {
  if (!canvas) return 0;
  toPage({ open: { title: text(title, n), width, height, resizable: !!resizable } });
  if (!resizable) {
    canvas.width = width;
    canvas.height = height;
  }
  return 1;
}

export function mw_size(out) {
  const v = new Int32Array(memory.buffer, out, 2);
  v[0] = canvas ? canvas.width : 0;
  v[1] = canvas ? canvas.height : 0;
}

// the next event as 7 numbers: 1, or 0 if there is none
export function mw_event(out) {
  const e = events.shift();
  if (!e) return 0;
  new Int32Array(memory.buffer, out, 7).set(e);
  return 1;
}

export function mw_set_title(p, n) {
  toPage({ title: text(p, n) });
}

export function mw_cursor(visible, locked) {
  toPage({ cursor: { visible: !!visible, locked: !!locked } });
}

export function mw_fullscreen(on) {
  toPage({ fullscreen: !!on });
}

// shows a pw x ph RGBA image, as large as fits the canvas with its proportions
export function mw_present(pixels, pw, ph) {
  if (!canvas || pw <= 0 || ph <= 0) return 0;
  if (!ctx2d) ctx2d = canvas.getContext("2d");
  if (!ctx2d) return 0;
  const bytes = new Uint8ClampedArray(memory.buffer, pixels, pw * ph * 4);
  const image = new ImageData(shared ? bytes.slice() : bytes, pw, ph);
  if (pw === canvas.width && ph === canvas.height) {
    ctx2d.putImageData(image, 0, 0);
    return 1;
  }
  if (!scratch || scratch.width !== pw || scratch.height !== ph) {
    scratch = new OffscreenCanvas(pw, ph);
  }
  scratch.getContext("2d").putImageData(image, 0, 0);
  const scale = Math.min(canvas.width / pw, canvas.height / ph);
  const w = Math.max(1, Math.floor(pw * scale));
  const h = Math.max(1, Math.floor(ph * scale));
  ctx2d.imageSmoothingEnabled = false;
  ctx2d.fillStyle = "#000";
  ctx2d.fillRect(0, 0, canvas.width, canvas.height);
  ctx2d.drawImage(scratch, (canvas.width - w) >> 1, (canvas.height - h) >> 1, w, h);
  return 1;
}

export function mw_close() {
  toPage({ close: true });
}

// std.input: the state of gamepad `index` as 16 button bytes and 8 axis floats: 1, or 0 if
// it is not connected
export function mw_pad(index, buttons, axes) {
  const p = pads.get(index);
  if (!p) return 0;
  new Uint8Array(memory.buffer, buttons, 16).set(p.buttons);
  new Float32Array(memory.buffer, axes, 8).set(p.axes);
  return 1;
}

// 1 once after gamepads came or went
export function mw_pads_changed() {
  const c = padsChanged;
  padsChanged = false;
  return c ? 1 : 0;
}

// ---------- the page side ----------
// key codes of std.input by KeyboardEvent.code
const KEYS = {
  Space: 37, Escape: 38, Enter: 39, Tab: 40, Backspace: 41, Insert: 42, Delete: 43, Home: 44,
  End: 45, PageUp: 46, PageDown: 47, ArrowLeft: 48, ArrowRight: 49, ArrowUp: 50, ArrowDown: 51,
  ShiftLeft: 52, ShiftRight: 53, ControlLeft: 54, ControlRight: 55, AltLeft: 56, AltRight: 57,
  MetaLeft: 58, MetaRight: 59, CapsLock: 60, Minus: 73, Equal: 74, BracketLeft: 75,
  BracketRight: 76, Backslash: 77, Semicolon: 78, Quote: 79, Backquote: 80, Comma: 81,
  Period: 82, Slash: 83, NumpadAdd: 94, NumpadSubtract: 95, NumpadMultiply: 96,
  NumpadDivide: 97, NumpadEnter: 98, NumpadDecimal: 99, PrintScreen: 100, ScrollLock: 101,
  Pause: 102, NumLock: 103, ContextMenu: 104,
};
for (let k = 0; k < 26; k++) KEYS["Key" + String.fromCharCode(65 + k)] = 1 + k;
for (let k = 0; k < 10; k++) {
  KEYS["Digit" + k] = 27 + k;
  KEYS["Numpad" + k] = 84 + k;
}
for (let k = 1; k <= 12; k++) KEYS["F" + k] = 60 + k;

// buttons of std.input (left, right, middle, x1, x2) by MouseEvent.button
const BUTTONS = [0, 2, 1, 3, 4];

let pageCanvas = null;
let wantLock = false;
let wantFull = false;

export function __marvin_page(api) {
  if (typeof document === "undefined") return;
  const c = api.options.canvas || document.querySelector("canvas") || document.body.appendChild(document.createElement("canvas"));
  pageCanvas = c;
  c.tabIndex = c.tabIndex >= 0 ? c.tabIndex : 0;
  const offscreen = api.options.threadsCanvas !== false && typeof c.transferControlToOffscreen === "function" && api.worker;
  const send = (ev) => api.send({ ev });
  const mods = (e) => (e.shiftKey ? 1 : 0) | (e.ctrlKey ? 2 : 0) | (e.altKey ? 4 : 0) | (e.metaKey ? 8 : 0);
  // a position in the pixels of the canvas's drawing size
  const at = (e) => {
    const r = c.getBoundingClientRect();
    const w = c.width || r.width;
    const h = c.height || r.height;
    return [Math.floor(((e.clientX - r.left) * w) / (r.width || 1)), Math.floor(((e.clientY - r.top) * h) / (r.height || 1))];
  };
  let resizable = false;
  let lastW = 0;
  let lastH = 0;
  const fit = () => {
    if (!resizable) return;
    const r = c.getBoundingClientRect();
    const ratio = globalThis.devicePixelRatio || 1;
    const w = Math.max(1, Math.round(r.width * ratio));
    const h = Math.max(1, Math.round(r.height * ratio));
    if (w === lastW && h === lastH) return;
    lastW = w;
    lastH = h;
    send([2, 0, w, h, 0, 0, 0]);
  };
  pageState.fit = fit;
  pageState.setResizable = (on) => {
    resizable = on;
    fit();
  };
  new ResizeObserver(fit).observe(c);
  addEventListener("keydown", (e) => {
    if (document.activeElement !== c && document.activeElement !== document.body) return;
    const key = KEYS[e.code] || 0;
    send([5, key, 0, 0, 0, mods(e), e.repeat ? 1 : 0]);
    if (e.key.length <= 2 && !e.ctrlKey && !e.metaKey && e.key.codePointAt(0) >= 32) {
      send([7, 0, 0, 0, e.key.codePointAt(0), mods(e), 0]);
    }
    // (the keys a page would act on: scrolling, the Tab order, F keys but the developer tools)
    if (key && !(e.ctrlKey || e.metaKey) && e.code !== "F12" && e.code !== "F5") e.preventDefault();
    pending();
  });
  addEventListener("keyup", (e) => send([6, KEYS[e.code] || 0, 0, 0, 0, mods(e), 0]));
  c.addEventListener("mousemove", (e) => {
    if (document.pointerLockElement === c) {
      api.send({ ev: [100, 0, e.movementX, e.movementY, 0, 0, 0] });
    } else {
      const [x, y] = at(e);
      send([8, 0, x, y, 0, mods(e), 0]);
    }
  });
  c.addEventListener("mousedown", (e) => {
    c.focus();
    const [x, y] = at(e);
    send([9, BUTTONS[e.button] ?? 0, x, y, 0, mods(e), 0]);
    pending();
  });
  addEventListener("mouseup", (e) => {
    const [x, y] = at(e);
    send([10, BUTTONS[e.button] ?? 0, x, y, 0, mods(e), 0]);
  });
  c.addEventListener("contextmenu", (e) => e.preventDefault());
  c.addEventListener(
    "wheel",
    (e) => {
      const unit = e.deltaMode === 1 ? 1 / 3 : 1 / 100;
      send([11, 0, Math.round(-e.deltaX * unit), Math.round(-e.deltaY * unit), 0, mods(e), 0]);
      e.preventDefault();
    },
    { passive: false },
  );
  addEventListener("focus", () => send([3, 0, 0, 0, 0, 0, 0]));
  addEventListener("blur", () => send([4, 0, 0, 0, 0, 0, 0]));
  document.addEventListener("visibilitychange", () => send([document.hidden ? 12 : 13, 0, 0, 0, 0, 0, 0]));
  // gamepads: their state when it changed, once per frame
  const seen = new Map();
  const padLoop = () => {
    const list = navigator.getGamepads ? navigator.getGamepads() : [];
    for (let i = 0; i < 4; i++) {
      const g = list[i];
      if (!g || !g.connected) {
        if (seen.has(i)) {
          seen.delete(i);
          api.send({ pad: { index: i, gone: true } });
        }
        continue;
      }
      // the standard mapping in the numbering of std.input (an Xbox-style pad under Linux)
      const b = (k) => (g.buttons[k] && g.buttons[k].pressed ? 1 : 0);
      const v = (k) => (g.buttons[k] ? g.buttons[k].value : 0);
      const buttons = [b(0), b(1), b(2), b(3), b(4), b(5), b(8), b(9), b(16), b(10), b(11), 0, 0, 0, 0, 0];
      const axes = [g.axes[0] || 0, g.axes[1] || 0, v(6) * 2 - 1, g.axes[2] || 0, g.axes[3] || 0, v(7) * 2 - 1, b(15) - b(14), b(13) - b(12)];
      const key = buttons.join("") + axes.map((x) => x.toFixed(3)).join(",");
      if (seen.get(i) !== key) {
        seen.set(i, key);
        api.send({ pad: { index: i, buttons, axes } });
      }
    }
    requestAnimationFrame(padLoop);
  };
  requestAnimationFrame(padLoop);
  if (offscreen) {
    const off = c.transferControlToOffscreen();
    api.send({ canvas: off }, [off]);
  } else {
    api.send({ canvas: c });
  }
}

const pageState = { fit: () => {}, setResizable: () => {} };

// what needs a gesture of the user is asked for at the next key or button press, if the
// browser refused it when the program asked
function pending() {
  const c = pageCanvas;
  if (!c) return;
  if (wantLock && document.pointerLockElement !== c && c.requestPointerLock) {
    try {
      const r = c.requestPointerLock();
      if (r && r.catch) r.catch(() => {});
    } catch {}
  }
  if (wantFull && !document.fullscreenElement && c.requestFullscreen) {
    c.requestFullscreen().catch(() => {});
  }
}

export function __marvin_page_message(m) {
  const c = pageCanvas;
  if (!c) return;
  if (m.open) {
    if (m.open.title) document.title = m.open.title;
    if (!m.open.resizable && !c.style.width) {
      c.style.width = m.open.width + "px";
      c.style.height = m.open.height + "px";
    }
    pageState.setResizable(m.open.resizable);
  } else if (m.title !== undefined) {
    document.title = m.title;
  } else if (m.cursor) {
    c.style.cursor = m.cursor.visible ? "" : "none";
    wantLock = m.cursor.locked;
    if (wantLock) pending();
    else if (document.pointerLockElement === c) document.exitPointerLock();
  } else if (m.fullscreen !== undefined) {
    wantFull = m.fullscreen;
    if (wantFull) pending();
    else if (document.fullscreenElement) document.exitFullscreen();
  }
}
