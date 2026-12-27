// SPDX-License-Identifier: Apache-2.0
// Runs one module that rattle-wasm built, with files kept in memory. For Node and for a Web Worker.
// Experimental, not verified.
import { createHost, run } from './host/host.mjs';

export function tool(module, { args, files = {}, stdin = new Uint8Array(0), random, onOutput } = {}) {
  const output = { out: [], err: [] };
  let at = 0;
  const keep = (name) => (chunk) => {
    output[name].push(chunk.slice());
    onOutput?.(name, chunk);
  };
  const io = {
    stdout: keep('out'),
    stderr: keep('err'),
    read(limit) {
      const chunk = stdin.subarray(at, at + limit);
      at += chunk.length;
      return chunk;
    },
    pending: () => stdin.length - at,
    waitInput: () => true,
    realtime: () => BigInt(Date.now()) * 1000000n,
    monotonic: () => BigInt(Math.round(performance.now() * 1e6)),
    sleep() {},
    random: random ?? ((target) => {
      for (let from = 0; from < target.length; from += 65536) {
        crypto.getRandomValues(target.subarray(from, from + 65536));
      }
    }),
    size: () => null,
  };
  const host = createHost(io, { args, files });
  const instance = new WebAssembly.Instance(module, host.imports(module));
  const outcome = run(instance, host);
  const text = (chunks) => new TextDecoder().decode(concat(chunks));
  return {
    status: outcome.status,
    reason: outcome.reason,
    stack: outcome.error?.stack,
    stdout: text(output.out),
    stderr: text(output.err),
    files: host.files.files,
    memoryBytes: instance.exports.memory.buffer.byteLength,
  };
}

export function concat(chunks) {
  const whole = new Uint8Array(chunks.reduce((sum, chunk) => sum + chunk.length, 0));
  let at = 0;
  for (const chunk of chunks) {
    whole.set(chunk, at);
    at += chunk.length;
  }
  return whole;
}
