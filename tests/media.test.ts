import assert from 'node:assert/strict';
import { test } from 'node:test';
import { NextRequest } from 'next/server';
import type { Client, Playback, Stream } from 'openhongguo';
import { directPlayback } from '../src/lib/server/media';
import { GET as playback } from '../src/app/api/playback/[id]/route';

const clear: Stream = { definition: '720p', codec: 'h264', protected: false, url: 'https://example.test/show.mp4' };
const model: Playback = { episode_id: '990000000000000001', protected: false, streams: [clear] };

test('direct playback prefers 720p, respects manual choices and falls back only to available streams', () => {
  const high = { ...clear, definition: '1080p', height: 1080, url: 'https://example.test/high.mp4' };
  const video = { ...model, streams: [high, clear] };
  assert.equal(directPlayback(video).src, clear.url);
  assert.equal(directPlayback(video, '1080p').src, high.url);
  assert.throws(() => directPlayback(video, '480p'), /清晰度/);
  assert.equal(directPlayback({ ...model, streams: [high] }).quality, '1080p');
});

test('protected or incompatible streams never become direct URLs', () => {
  assert.throws(() => directPlayback({ ...model, protected: true }), /授权/);
  assert.throws(() => directPlayback({ ...model, audio_url: 'https://example.test/audio' }), /音视频/);
  for (const change of [{ protected: true }, { encryption: 'cenc' }, { dash: true }, { url: 'http://example.test/a' },
    { url: 'https://user:pass@example.test/a' }, { codec: 'unsupported' }, { url: 'broken' }]) {
    assert.throws(() => directPlayback({ ...model, streams: [{ ...clear, ...change }] }), /授权|直接播放/);
  }
});

test('HLS playlists go to the native player', () => {
  const url = 'https://example.test/show.m3u8';
  assert.equal(directPlayback({ ...model, streams: [{ ...clear, hls: true, url }] }).hls, true);
});

test('playback endpoint returns only clear media metadata and never fetches video', async (t) => {
  const state = globalThis as typeof globalThis & { piankeClient?: Promise<Client> };
  const previous = state.piankeClient;
  t.after(() => { state.piankeClient = previous; });
  const streams = [{ ...clear, protected: true, definition: '1080p', url: 'https://example.test/private' },
    { ...clear, backup_url: 'https://example.test/backup' }];
  const mock = { playback: { ...model, streams } };
  state.piankeClient = Promise.resolve({ resolvePlayback: async () => mock } as unknown as Client);
  const fetch = t.mock.method(globalThis, 'fetch', () => { throw new Error('Unexpected network request'); });
  const id = model.episode_id;
  const call = () => playback(new NextRequest('http://localhost/api/playback/' + id + '?source=live'), { params: Promise.resolve({ id }) });
  const result = await call();
  assert.equal(result.status, 200);
  assert.deepEqual(await result.json(), { src: clear.url, source: 'live', quality: '720p', qualities: ['720p'] });
  mock.playback.protected = true;
  const denied = await call();
  assert.equal(denied.status, 403);
  assert.equal((await denied.json()).error.code, 'DRM_PROTECTED');
  assert.equal(fetch.mock.callCount(), 0);
});
