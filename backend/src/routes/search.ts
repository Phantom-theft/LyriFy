import type { FastifyInstance } from 'fastify';
import { validationError } from '../errors.js';
import { SearchQuerySchema } from '../models/media.js';
import type { MediaService } from '../services/media-service.js';

export async function registerSearchRoutes(
  app: FastifyInstance,
  mediaService: MediaService,
): Promise<void> {
  app.get('/v1/search', async (request) => {
    const parsed = SearchQuerySchema.safeParse(request.query);
    if (!parsed.success) {
      throw validationError('Invalid search query.', {
        issues: parsed.error.issues.map((issue) => ({
          path: issue.path.join('.'),
          message: issue.message,
        })),
      });
    }

    const items = await mediaService.search(parsed.data.q, parsed.data.limit);
    return { items };
  });
}
