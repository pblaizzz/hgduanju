import { execFileSync } from 'node:child_process';
import { test } from 'node:test';

test('SDK can initialize without synchronous require of ES modules', () => {
  const flags = process.allowedNodeEnvironmentFlags.has('--no-experimental-require-module')
    ? ['--no-experimental-require-module'] : [];
  execFileSync(process.execPath, [...flags, '--input-type=module', '-e', `
    import { createClient } from 'openhongguo';
    await createClient({ transport: async () => { throw new Error('Unexpected network request'); } });
  `], { timeout: 10000 });
});
