import type { Playback, Stream } from 'openhongguo';
import { validDemoEpisode } from '../demo';
import { AppError, type PlaybackInfo, type Source } from '../types';
import { assertLiveId, getClient } from './catalog';

const label = (stream: Stream) => stream.definition || stream.quality || '原画';
const avc = (stream: Stream) => /^(h264|avc|avc1)$/i.test(stream.codec || '');

function playable(stream: Stream): stream is Stream & { url: string } {
  if (stream.protected !== false || stream.encryption || stream.dash || !stream.url) return false;
  if (!stream.hls && !avc(stream) && !/^(hevc|h265|hvc1)$/i.test(stream.codec || '')) return false;
  if (!URL.canParse(stream.url)) return false;
  const url = new URL(stream.url);
  return url.protocol === 'https:' && !url.username && !url.password;
}

export function directPlayback(playback: Playback, quality = ''): PlaybackInfo {
  if (playback.protected !== false || (playback.streams.length > 0 && playback.streams.every((item) => item.protected || item.encryption))) {
    throw new AppError('DRM_PROTECTED', '该集需要授权播放，请在官方平台观看。', 403);
  }
  if (playback.audio_url) {
    throw new AppError('SEPARATE_AUDIO', '该集的音视频分开提供，当前播放器不支持直接播放。', 422);
  }
  const streams = playback.streams.filter(playable);
  if (!streams.length) throw new AppError('NO_DIRECT_STREAM', '该集没有可直接播放的 HTTPS 视频或兼容格式。', 422);
  const qualities = [...new Set(streams.map(label))];
  const preferred = quality || (qualities.includes('720p') ? '720p' : '');
  const choices = preferred ? streams.filter((item) => label(item) === preferred) : streams;
  const stream = choices.sort((a, b) => Number(avc(b)) - Number(avc(a)) || (b.height || 0) - (a.height || 0))[0];
  if (!stream) throw new AppError('CONTENT_UNAVAILABLE', '该清晰度不支持直接播放，请选择其他清晰度。', 404);
  return { src: stream.url, quality: label(stream), qualities, source: 'live', ...(stream.hls && { hls: true }) };
}

export async function getPlaybackInfo(id: string, source: Source, quality = ''): Promise<PlaybackInfo> {
  if (source === 'demo') {
    if (!validDemoEpisode(id)) throw new AppError('CONTENT_UNAVAILABLE', '没有找到这个体验分集。', 404);
    return { src: '/sample/trailer.mp4', quality: '480p', qualities: ['480p'], source };
  }
  assertLiveId(id);
  const client = await getClient();
  const { playback } = await client.resolvePlayback(id);
  return directPlayback(playback, quality);
}
