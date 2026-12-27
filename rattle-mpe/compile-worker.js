// SPDX-License-Identifier: Apache-2.0
// Compiles one program with the compiler and the generator, both as modules, and runs what they made.
// The page keeps what the first worker fetched, and gives it to the next one.
import { compile } from './compile.mjs';
import { runModule, unpacked } from './run.mjs';

const TOOLS = { 'rattlec.wasm': 'compiler', 'gen.wasm': 'generator' };

// `files` is [name, bytes as stored] for each file in `folder`.
async function fetched({ folder, files }) {
  const all = files.reduce((sum, [, size]) => sum + size, 0);
  let have = 0;
  const kept = { tools: {}, library: {} };
  await Promise.all(files.map(async ([name]) => {
    const answer = await fetch(`${folder}/${name}.gz`);
    if (!answer.ok) throw new Error(`${name}: HTTP ${answer.status}`);
    const chunks = [];
    for (const reader = answer.body.getReader(); ;) {
      const { done, value } = await reader.read();
      if (done) break;
      chunks.push(value);
      have += value.length;
      postMessage({ type: 'fetching', part: Math.min(1, have / all) });
    }
    const bytes = await unpacked(new Uint8Array(await new Blob(chunks).arrayBuffer()));
    if (TOOLS[name]) kept.tools[TOOLS[name]] = await WebAssembly.compile(bytes);
    else kept.library[name] = bytes;
  }));
  return kept;
}

// The word is refused wherever it stands, also in a comment or a text: then nothing has to be right about where those end.
function unsafeLine(source) {
  const at = source.search(/\bunsafe\b/);
  return at < 0 ? 0 : source.slice(0, at).split('\n').length;
}

onmessage = async ({ data }) => {
  try {
    const line = unsafeLine(data.source);
    if (line) {
      postMessage({ type: 'refused', message: `main.rs:${line}: this page doesn't take the word "unsafe": nothing checks such code, and it can give wrong answers without a message\n` });
      return;
    }
    let { kept } = data;
    if (!kept) {
      kept = await fetched(data);
      postMessage({ type: 'fetched', kept });
    }
    postMessage({ type: 'compiling' });
    const built = compile(kept.tools, kept.library, data.source);
    const time = Object.values(built.times).reduce((sum, one) => sum + one, 0);
    if (!built.ok) {
      postMessage({ type: 'refused', message: built.message, time });
      return;
    }
    postMessage({ type: 'compiled', time, size: built.module.length });
    await runModule(await WebAssembly.compile(built.module), data);
  } catch (error) {
    postMessage({ type: 'failed', reason: String(error) });
  }
};
