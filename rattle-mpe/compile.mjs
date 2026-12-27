// SPDX-License-Identifier: Apache-2.0
// Compiles one program with the compiler and the generator, both as modules, and runs it.
// For Node and for a Web Worker. Experimental, not verified.
import { tool } from './tool.mjs';

export const LIBRARY = [
  // name, dependencies, as tools/rattle-mac/crates.py has them
  ['core', []],
  ['os', ['core']],
  ['access', ['core', 'os']],
  ['global', ['core']],
  ['alloc', ['core', 'global']],
  ['heap', ['core', 'access', 'os']],
  ['std', ['core', 'access', 'alloc', 'global', 'heap', 'os']],
];
const NAMES = LIBRARY.map(([name]) => name).join(',');

export function words(step, name, dependencies, root) {
  const list = [step, '--library-crates', NAMES, '--crate-name', name, '--target', 'x86_64-linux'];
  for (const dependency of dependencies) {
    list.push('--interface', `lib/${dependency}.rti`, '--codegen-interface', `lib/${dependency}.rtc`);
  }
  if (step === 'interface') {
    list.push('--output', `lib/${name}.rti`, '--codegen-output', `lib/${name}.rtc`);
  } else {
    list.push('--output', `lib/${name}.mir`);
  }
  list.push(root);
  return list;
}

/// `tools` has the two modules, compiler and generator. `library` maps `lib/NAME.EXT` to bytes.
///
/// `root` names the source. By default it is `main.rs`, which gives the program Rattle's Rust dialect, where
/// overflow and an index out of bounds panic. In a `.rt` file they aren't checked at run time: they are proof
/// obligations, and nothing here proves them. The source can't change the dialect of a `.rs` file.
export function compile(tools, library, source, root = 'main.rs') {
  const times = {};
  const memory = {};
  const timed = (name, module, options) => {
    const start = performance.now();
    const result = tool(module, options);
    times[name] = performance.now() - start;
    memory[name] = result.memoryBytes;
    return result;
  };
  const failed = (step, result) => ({
    ok: false,
    step,
    times,
    memory,
    message: result.stderr + (result.reason === 'returned' || result.reason === 'exit' ? '' : `${result.reason}\n`),
  });

  const front = timed('compile', tools.compiler, {
    args: ['rattle', ...words('mir', 'main', ['core', 'std'], root)],
    files: { ...library, [root.replace(/^\//, '')]: new TextEncoder().encode(source) },
  });
  const mir = front.files.get('lib/main.mir');
  if (front.status !== 0 || !mir) return failed('compile', front);

  const files = { 'main.mir': mir };
  for (const [name] of LIBRARY) files[`${name}.mir`] = library[`lib/${name}.mir`];
  const back = timed('generate', tools.generator, {
    args: ['gen', '--crate-name', 'main', '--output', 'out.wasm', ...LIBRARY.map(([name]) => `${name}.mir`), 'main.mir'],
    files,
  });
  const module = back.files.get('out.wasm');
  if (back.status !== 0 || !module) return failed('generate', back);
  return { ok: true, times, memory, mir, module: module.slice() };
}
