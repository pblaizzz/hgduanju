import { fetchApi } from './client';
import type { PlaybackInfo, Source } from './types';

type Buffered = { info: PlaybackInfo; blob?: Blob };

// One slot per watch page. The player takes ownership of it on an episode change.
export function createEpisodeBuffer(source: Source) {
  let slot: { id: string; controller: AbortController; result: Promise<Buffered | null> } | undefined;

  function request(id: string, quality: string, signal: AbortSignal) {
    return fetchApi<PlaybackInfo>(`/api/playback/${encodeURIComponent(id)}?${new URLSearchParams({ source, quality })}`, signal);
  }

  async function download(id: string, signal: AbortSignal): Promise<Buffered> {
    const info = await request(id, '', signal);
    if (info.hls) return { info };
    try {
      signal.throwIfAborted();
      const response = await fetch(info.src, { signal, priority: 'low' });
      if (response.status === 200 && response.headers.get('content-type')?.startsWith('video/mp4')) {
        const blob = await response.blob();
        if (blob.size) return { info, blob };
      }
    } catch { /* The media URL can still be streamed by the player. */ }
    return { info };
  }

  function clear() {
    slot?.controller.abort();
    slot = undefined;
  }

  function preload(id: string) {
    if (slot?.id === id) return slot.result;
    clear();
    const controller = new AbortController();
    const result = download(id, controller.signal).catch(() => null);
    slot = { id, controller, result };
    return result;
  }

  async function load(id: string, quality: string, signal: AbortSignal): Promise<Buffered> {
    if (slot?.id === id && !quality) {
      const pending = slot;
      slot = undefined;
      const abort = () => pending.controller.abort();
      signal.addEventListener('abort', abort, { once: true });
      const cached = await pending.result;
      signal.removeEventListener('abort', abort);
      signal.throwIfAborted();
      if (cached) return cached;
    } else if (slot?.id === id || !quality) {
      clear();
    }
    return { info: await request(id, quality, signal) };
  }

  return { preload, load, clear };
}
