// SPDX-License-Identifier: Apache-2.0
// Fetches one module, runs it and reports its output.
import { runModule, unpacked } from './run.mjs';

onmessage = async ({ data }) => {
  try {
    const answer = await fetch(data.module);
    if (!answer.ok) throw new Error(`${data.module}: HTTP ${answer.status}`);
    const bytes = await unpacked(new Uint8Array(await answer.arrayBuffer()));
    await runModule(await WebAssembly.compile(bytes), data);
  } catch (error) {
    postMessage({ type: 'failed', reason: String(error) });
  }
};
