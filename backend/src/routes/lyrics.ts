import type { FastifyInstance } from 'fastify';
import { validationError } from '../errors.js';
import { LyricsLookupQuerySchema } from '../models/lyrics.js';
import type { LyricsService } from '../services/lyrics/lyrics-service.js';

/**
 * M4.2 lyrics routes — resolves media metadata, then queries LyricsProvider.
 * Not auth-gated (same as /v1/media/:id); provider secrets stay server-side.
 */
export async function registerLyricsRoutes(
  app: FastifyInstance,
  lyrics: LyricsService,
): Promise<void> {
  app.get<{
    Params: { id: string };
    Querystring: { title?: string; artist?: string };
  }>('/v1/media/:id/lyrics', async (request) => {
    const mediaId = request.params.id?.trim();
    if (!mediaId) {
      throw validationError('Media id is required.');
    }

    const query = LyricsLookupQuerySchema.safeParse(request.query ?? {});
    if (!query.success) {
      throw validationError('Invalid lyrics query.', {
        issues: query.error.issues.map((issue) => ({
          path: issue.path.join('.'),
          message: issue.message,
        })),
      });
    }

    return lyrics.getForMedia({
      mediaId,
      title: query.data.title,
      artist: query.data.artist,
    });
  });
}
