// The JavaScript side of std.audio for --target wasm (std/audio_web.marv): an AudioContext at
// the program's sample rate and an AudioWorklet that plays the chunks the program sends.
// Written next to a program that uses std.audio; src/wasm/loader.mjs describes the
// `__marvin_*` exports.
//
// The audio is the page's (a worker has none): the program side sends samples to the page
// side, which hands them to the worklet; the worklet reports how many frames it has played,
// and the program side works out from that how much room the device has.

// ---------- the program side ----------
let memory = null;
let toPage = () => {};
let hasPage = false;
let rate = 0;
let channels = 0;
let bufferFrames = 0;
let sent = 0;
let consumed = 0; // frames the worklet had played at `consumedAt`
let consumedAt = 0;
let running = false;
let underruns = 0;

export function __marvin_init(m) {
  memory = m.memory;
}

export function __marvin_program(api) {
  toPage = api.toPage;
}

export function __marvin_message(m) {
  if (m.hello) hasPage = true;
  else if (m.report) {
    consumed = m.report.consumed;
    consumedAt = performance.now();
    running = true;
    underruns = m.report.under;
  }
}

export function ma_open(r, ch, frames) {
  if (!hasPage) return 0;
  rate = r;
  channels = ch;
  bufferFrames = frames;
  sent = consumed = 0;
  running = false;
  toPage({ open: { rate, channels } });
  return 1;
}

// the frames the device has room for
export function ma_avail() {
  // (what the worklet has played by now: its last report, and the time since)
  let played = consumed;
  if (running) played = Math.min(sent, consumed + ((performance.now() - consumedAt) * rate) / 1000);
  return Math.max(0, Math.floor(bufferFrames - (sent - played)));
}

export function ma_write(p, frames) {
  const src = new Int16Array(memory.buffer, p, frames * channels);
  const chunk = new Float32Array(frames * channels);
  for (let i = 0; i < chunk.length; i++) chunk[i] = src[i] / 32768;
  sent += frames;
  toPage({ chunk });
}

export const ma_underruns = () => underruns;

export function ma_close() {
  toPage({ close: true });
}

// ---------- the page side ----------
const PROCESSOR = `
class MarvinAudio extends AudioWorkletProcessor {
  constructor(o) {
    super();
    this.ch = o.processorOptions.channels;
    this.q = [];
    this.off = 0;
    this.consumed = 0;
    this.under = 0;
    this.n = 0;
    this.started = false;
    this.port.onmessage = (e) => this.q.push(e.data);
  }
  process(inputs, outputs) {
    const out = outputs[0];
    const frames = out[0].length;
    let i = 0;
    while (i < frames && this.q.length) {
      const c = this.q[0];
      const n = Math.min(c.length / this.ch - this.off, frames - i);
      for (let ch = 0; ch < out.length; ch++) {
        const o = out[ch];
        const s = ch < this.ch ? ch : 0;
        for (let k = 0; k < n; k++) o[i + k] = c[(this.off + k) * this.ch + s];
      }
      this.off += n;
      i += n;
      if (this.off * this.ch >= c.length) {
        this.q.shift();
        this.off = 0;
      }
    }
    this.consumed += i;
    if (i < frames && this.started) this.under++;
    if (i > 0) this.started = true;
    if (++this.n % 8 === 0) this.port.postMessage({ consumed: this.consumed, under: this.under });
    return true;
  }
}
registerProcessor("marvin-audio", MarvinAudio);
`;

let send = () => {};
let context = null;
let node = null;
let waiting = [];

export function __marvin_page(api) {
  if (typeof AudioContext === "undefined" || typeof document === "undefined") return;
  send = api.send;
  send({ hello: true });
  // a browser plays nothing before the user has acted on the page
  const resume = () => {
    if (context && context.state === "suspended") context.resume();
  };
  addEventListener("keydown", resume);
  addEventListener("mousedown", resume);
  addEventListener("touchstart", resume);
}

export async function __marvin_page_message(m) {
  if (m.open) {
    if (context) context.close();
    node = null;
    waiting = [];
    const ctx = (context = new AudioContext({ sampleRate: m.open.rate, latencyHint: "interactive" }));
    const url = URL.createObjectURL(new Blob([PROCESSOR], { type: "text/javascript" }));
    await ctx.audioWorklet.addModule(url);
    URL.revokeObjectURL(url);
    if (context !== ctx) return;
    node = new AudioWorkletNode(ctx, "marvin-audio", {
      numberOfInputs: 0,
      outputChannelCount: [2],
      processorOptions: { channels: m.open.channels },
    });
    node.port.onmessage = (e) => send({ report: e.data });
    node.connect(ctx.destination);
    for (const c of waiting) node.port.postMessage(c, [c.buffer]);
    waiting = [];
  } else if (m.chunk) {
    // (chunks sent while the worklet is loading wait for it)
    if (node) node.port.postMessage(m.chunk, [m.chunk.buffer]);
    else waiting.push(m.chunk);
  } else if (m.close) {
    if (context) context.close();
    context = null;
    node = null;
  }
}
