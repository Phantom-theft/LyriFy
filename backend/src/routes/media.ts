import type { FastifyInstance } from 'fastify';
import { validationError } from '../errors.js';
import type { MediaService } from '../services/media-service.js';

export async function registerMediaRoutes(
  app: FastifyInstance,
  mediaService: MediaService,
): Promise<void> {
  app.get<{ Params: { id: string } }>('/v1/media/:id', async (request) => {
    const id = request.params.id?.trim();
    if (!id) {
      throw validationError('Media id is required.');
    }
    return mediaService.getMedia(id);
  });

  app.get<{ Params: { id: string } }>(
    '/v1/media/:id/playback',
    async (request) => {
      const id = request.params.id?.trim();
      if (!id) {
        throw validationError('Media id is required.');
      }
      return mediaService.getPlayback(id);
    },
  );
}
