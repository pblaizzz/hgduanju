import { NextRequest, NextResponse } from 'next/server';
import { assertLiveId, getClient } from '@/lib/server/catalog';
import { apiError } from '@/lib/server/http';
import { AppError } from '@/lib/types';

export const runtime = 'nodejs';
export const maxDuration = 30;

export async function GET(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  try {
    if ((request.headers.get('x-pianke-client') || '').toLowerCase() !== 'ios') {
      throw new AppError('CLIENT_NOT_ALLOWED', '该接口仅供片刻剧场 App 使用。', 403);
    }

    const expectedToken = process.env.PIANKE_APP_TOKEN;
    if (expectedToken) {
      const providedToken = request.headers.get('x-pianke-token') || request.headers.get('authorization')?.replace(/^Bearer\s+/i, '');
      if (providedToken !== expectedToken) throw new AppError('UNAUTHORIZED', 'App 身份校验失败。', 401);
    }

    const { id } = await context.params;
    assertLiveId(id);

    const client = await getClient();
    const result = await client.resolvePlayback(id);
    const playback = result.playback;

    return NextResponse.json({
      episodeId: id,
      playback: {
        protected: playback.protected,
        audioUrl: playback.audio_url || null,
        expiresAt: playback.expires_at || null,
        streams: playback.streams.map((stream) => ({
          url: stream.url || null,
          backupUrl: stream.backup_url || null,
          definition: stream.definition || stream.quality || '原画',
          quality: stream.quality || null,
          codec: stream.codec || null,
          width: stream.width || null,
          height: stream.height || null,
          bitrate: stream.bitrate || null,
          size: stream.size || null,
          protected: stream.protected,
          encryption: stream.encryption || null,
          hls: stream.hls || false,
          dash: stream.dash || false,
        })),
      },
      contentKey: result.contentKey ? { key: result.contentKey.key, version: result.contentKey.version || null } : null,
      contentKeyError: result.contentKeyError ? { code: result.contentKeyError.code, message: result.contentKeyError.message } : null,
    }, { headers: { 'Cache-Control': 'no-store' } });
  } catch (error) {
    return apiError(error);
  }
}
