/**
 * Finds the notes in a recording with Spotify's Basic Pitch. Run as its own process, because it keeps
 * a CPU core busy: `node pitch-worker.mjs <mono 22.05 kHz f32le file>`. Prints {"notes": [...]}.
 */
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';

const require = createRequire(import.meta.url);
// TensorFlow prints advice to the console; stdout is only for the answer.
console.log = console.info = console.warn = () => {};
const tf = require('@tensorflow/tfjs-core');
const converter = require('@tensorflow/tfjs-converter');
const wasm = require('@tensorflow/tfjs-backend-wasm');
const { BasicPitch, noteFramesToTime, outputToNotesPoly } = require('@spotify/basic-pitch');

wasm.setWasmPaths(`${dirname(require.resolve('@tensorflow/tfjs-backend-wasm/package.json'))}/dist/`);
await tf.setBackend('wasm');
await tf.ready();
// The model leaves out the number type of one operation, which this backend needs.
const fill = tf.getKernel('Fill', 'wasm');
tf.unregisterKernel('Fill', 'wasm');
tf.registerKernel({ ...fill, kernelFunc: (a) => fill.kernelFunc({ ...a, attrs: { ...a.attrs, dtype: a.attrs.dtype ?? 'float32' } }) });

const modelDir = join(dirname(require.resolve('@spotify/basic-pitch/package.json')), 'model');
const spec = JSON.parse(readFileSync(join(modelDir, 'model.json'), 'utf8'));
const weights = readFileSync(join(modelDir, 'group1-shard1of1.bin'));
const model = converter.loadGraphModel({
  load: async () => ({
    modelTopology: spec.modelTopology,
    weightSpecs: spec.weightsManifest.flatMap((w) => w.weights),
    weightData: weights.buffer.slice(weights.byteOffset, weights.byteOffset + weights.byteLength),
    format: spec.format,
  }),
});

const raw = readFileSync(process.argv[2]);
const audio = new Float32Array(raw.buffer.slice(raw.byteOffset, raw.byteOffset + (raw.byteLength & ~3)));
const frames = [];
const onsets = [];
await new BasicPitch(model).evaluateModel(
  audio,
  (f, o) => {
    frames.push(...f);
    onsets.push(...o);
  },
  () => {},
);
const notes = noteFramesToTime(outputToNotesPoly(frames, onsets, 0.5, 0.3, 11)).map((n) => ({
  midi: n.pitchMidi,
  startMs: Math.round(n.startTimeSeconds * 1000),
  durMs: Math.round(n.durationSeconds * 1000),
  amplitude: n.amplitude,
}));
process.stdout.write(JSON.stringify({ notes }));
