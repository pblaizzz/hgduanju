import assert from 'node:assert/strict';
import { test } from 'node:test';
import { NextRequest } from 'next/server';
import type { Client } from 'openhongguo';
import { GET as appPlayback } from '../src/app/api/app/playback/[id]/route';

test('native app playback exposes encrypted streams and key only to app clients', async (t) => {
  const state = globalThis as typeof globalThis & { piankeClient?: Promise<Client> };
  const previous = state.piankeClient;
  t.after(() => { state.piankeClient = previous; });

  const episodeId = '990000000000000001';
  const result = {
    playback: {
      episode_id: episodeId,
      protected: true,
      expires_at: 123,
      streams: [{
        url: 'https://example.test/video', backup_url: 'https://example.test/backup',
        definition: '720p', quality: 'normal', codec: 'bytevc1', protected: true,
        encryption: 'cenc-aes-ctr', hls: false, dash: false, width: 1280, height: 720,
        bitrate: 123, size: 456,
      }],
    },
    contentKey: { key: '00112233445566778899aabbccddeeff', version: 'v1' },
  };
  state.piankeClient = Promise.resolve({ resolvePlayback: async () => result } as unknown as Client);

  const context = { params: Promise.resolve({ id: episodeId }) };
  const response = await appPlayback(new NextRequest(`http://localhost/api/app/playback/${episodeId}`, {
    headers: { 'x-pianke-client': 'ios' },
  }), context);
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.episodeId, episodeId);
  assert.equal(body.playback.protected, true);
  assert.equal(body.playback.audioUrl, null);
  assert.equal(body.playback.streams.length, 1);
  assert.deepEqual(body.playback.streams[0], {
    url: 'https://example.test/video', backupUrl: 'https://example.test/backup',
    definition: '720p', quality: 'normal', codec: 'bytevc1', width: 1280, height: 720,
    bitrate: 123, size: 456, protected: true, encryption: 'cenc-aes-ctr', hls: false, dash: false,
  });
  assert.equal(body.contentKey.key, '00112233445566778899aabbccddeeff');

  const denied = await appPlayback(new NextRequest(`http://localhost/api/app/playback/${episodeId}`), context);
  assert.equal(denied.status, 403);
  assert.equal((await denied.json()).error.code, 'CLIENT_NOT_ALLOWED');
});
