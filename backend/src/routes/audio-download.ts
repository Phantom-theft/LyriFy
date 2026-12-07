import type { FastifyInstance } from 'fastify';
import { createReadStream } from 'node:fs';
import { stat } from 'node:fs/promises';
import type { AudioJobService } from '../services/audio-job-service.js';

/**
 * Signed MP3 download — authorization is the HMAC signature, not Bearer auth.
 * Filesystem paths are never accepted from the client.
 */
export async function registerAudioDownloadRoutes(
  app: FastifyInstance,
  audioJobs: AudioJobService,
): Promise<void> {
  app.get<{
    Querystring: { jobId?: string; expires?: string; sig?: string };
  }>('/v1/audio/download', async (request, reply) => {
    const opened = await audioJobs.openSignedDownload({
      jobId: request.query.jobId,
      expires: request.query.expires,
      sig: request.query.sig,
    });

    reply
      .header('Content-Type', opened.contentType)
      .header(
        'Content-Disposition',
        `attachment; filename="${sanitizeFileName(opened.fileName)}"`,
      )
      .header('Cache-Control', 'private, no-store');

    if (opened.localPath) {
      try {
        const info = await stat(opened.localPath);
        if (info.isFile()) {
          reply.header('Content-Length', info.size);
          return reply.send(createReadStream(opened.localPath));
        }
      } catch {
        // fall through to in-memory buffer
      }
    }

    reply.header('Content-Length', opened.buffer.byteLength);
    return reply.send(opened.buffer);
  });
}

function sanitizeFileName(name: string): string {
  const cleaned = name.replace(/[^\w.\-]+/g, '_').slice(0, 128);
  return cleaned.length > 0 ? cleaned : 'audio.mp3';
}
