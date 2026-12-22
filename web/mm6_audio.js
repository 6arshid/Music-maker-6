// Edner records 6: the audio worklet that plays the engine's sound.
//
// The engine renders on a thread of its own into a ring in its memory (see
// native/mm6_engine/src/web.rs). This processor copies one render quantum
// at a time out of the ring to the speakers, and wakes the render thread to
// fill it again. It never waits and never allocates: when the ring holds too
// little, it plays silence and counts it.
//
// Ring counters (Int32, in this order): frames written, frames played, the
// render thread that owns the ring, times silence was played.

class Mm6Output extends AudioWorkletProcessor {
  constructor(options) {
    super();
    const o = options.processorOptions;
    const buffer = o.memory.buffer;
    this.head = new Int32Array(buffer, o.head, 4);
    this.data = new Float32Array(buffer, o.data, o.frames * o.channels);
    this.mask = o.frames - 1;
    this.channels = o.channels;
  }

  process(inputs, outputs) {
    const out = outputs[0];
    if (!out || out.length === 0) return true;
    const n = out[0].length;
    const head = this.head;
    const written = Atomics.load(head, 0);
    const played = Atomics.load(head, 1);
    if (((written - played) | 0) < n) {
      for (const channel of out) channel.fill(0);
      // Silence before the engine's first frames is no gap.
      if (written !== 0) Atomics.add(head, 3, 1);
      Atomics.notify(head, 1);
      return true;
    }
    const data = this.data;
    const mask = this.mask;
    const c = this.channels;
    const left = out[0];
    const right = out.length > 1 ? out[1] : null;
    for (let i = 0; i < n; i++) {
      const at = ((played + i) & mask) * c;
      left[i] = data[at];
      if (right) right[i] = data[at + 1];
    }
    Atomics.store(head, 1, (played + n) | 0);
    // The render thread waits on this counter for room in the ring.
    Atomics.notify(head, 1);
    return true;
  }
}

registerProcessor('mm6-output', Mm6Output);
