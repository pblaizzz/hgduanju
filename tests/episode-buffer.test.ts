import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createEpisodeBuffer } from '../src/lib/episode-buffer';

const info = { src: 'https://example.test/2.mp4', quality: '480p', qualities: ['480p'], source: 'live' };
const video = () => new Response('video', { headers: { 'Content-Type': 'video/mp4' } });
const signal = () => new AbortController().signal;

test('the next episode uses one in-flight request and a complete browser blob', async (t) => {
  const calls: string[] = [];
  t.mock.method(globalThis, 'fetch', async (url: string) => {
    calls.push(url);
    return url === info.src ? video() : Response.json(info);
  });
  const buffer = createEpisodeBuffer('live');
  buffer.preload('2');
  buffer.preload('2');
  const result = await buffer.load('2', '', signal());
  assert.equal(await result.blob?.text(), 'video');
  assert.deepEqual(result.info, info);
  assert.deepEqual(calls, ['/api/playback/2?source=live&quality=', info.src]);
});

test('skipping an episode or disabling preload cancels the pending download', async (t) => {
  const signals: AbortSignal[] = [];
  t.mock.method(globalThis, 'fetch', async (_: string, options: RequestInit) => {
    signals.push(options.signal!);
    return Response.json(info);
  });
  const buffer = createEpisodeBuffer('live');
  buffer.preload('2');
  await buffer.load('3', '', signal());
  assert.equal(signals[0].aborted, true);
  buffer.preload('4');
  buffer.clear();
  assert.equal(signals.at(-1)?.aborted, true);
});

test('failed prefetch falls back to ordinary playback and does not retry on every time update', async (t) => {
  const fetch = t.mock.method(globalThis, 'fetch', async (url: string) =>
    url === info.src ? new Response(null, { status: 502 }) : Response.json(info));
  const buffer = createEpisodeBuffer('live');
  await buffer.preload('2');
  buffer.preload('2');
  const result = await buffer.load('2', '', signal());
  assert.equal(result.blob, undefined);
  assert.deepEqual(result.info, info);
  assert.equal(fetch.mock.callCount(), 2);
});

test('finished preloads are consumed once and explicit quality bypasses the default', async (t) => {
  const calls: string[] = [];
  t.mock.method(globalThis, 'fetch', async (url: string) => {
    calls.push(url);
    return url === info.src ? video() : Response.json(info);
  });
  const buffer = createEpisodeBuffer('live');
  await buffer.preload('2');
  assert.ok((await buffer.load('2', '', signal())).blob);
  assert.equal(calls.length, 2);
  assert.equal((await buffer.load('2', '720p', signal())).blob, undefined);
  assert.ok(calls.at(-1)?.endsWith('quality=720p'));
});

test('playback is requested normally after a failed background lookup', async (t) => {
  let attempts = 0;
  t.mock.method(globalThis, 'fetch', async () => ++attempts === 1
    ? Response.json({ error: { message: 'Unavailable' } }, { status: 502 })
    : Response.json(info));
  const buffer = createEpisodeBuffer('live');
  await buffer.preload('2');
  assert.deepEqual(await buffer.load('2', '', signal()), { info });
  assert.equal(attempts, 2);
});

test('HLS preloading leaves playlist handling to the native media player', async (t) => {
  const playlist = { ...info, hls: true, src: 'https://example.test/video.m3u8' };
  const fetch = t.mock.method(globalThis, 'fetch', async () => Response.json(playlist));
  const buffer = createEpisodeBuffer('live');
  await buffer.preload('2');
  assert.deepEqual(await buffer.load('2', '', signal()), { info: playlist });
  assert.equal(fetch.mock.callCount(), 1);
});
