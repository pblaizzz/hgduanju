import { existsSync, writeFileSync } from 'node:fs';

// openhongguo 0.4.2 loads the Go runtime with require() inside an ESM package.
// Scope CommonJS to dist so the SDK entry point stays an ES module.
const dist = new URL('./dist/', import.meta.resolve('openhongguo'));
const marker = new URL('package.json', dist);
if (existsSync(new URL('wasm_exec.js', dist)) && !existsSync(marker)) {
  writeFileSync(marker, '{"type":"commonjs"}\n');
}
