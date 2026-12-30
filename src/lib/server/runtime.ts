import { tmpdir } from 'node:os';
import path from 'node:path';
import { nodeTransport } from 'openhongguo';
import { curlTransport } from './transport';

const vercel = process.env.VERCEL === '1';
export const cacheRoot = vercel ? path.join(tmpdir(), 'pianke') : path.join(process.cwd(), '.cache');
export const transport = vercel ? nodeTransport({ timeoutMs: 15_000 }) : curlTransport;
