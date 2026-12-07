import type { FastifyInstance } from 'fastify';
import type { HomeService } from '../services/home-service.js';

/**
 * GET /v1/home — Popular / Recommended / Recent discovery feed.
 * Not auth-gated (same as search/media metadata).
 */
export async function registerHomeRoutes(
  app: FastifyInstance,
  home: HomeService,
): Promise<void> {
  app.get('/v1/home', async () => {
    return home.getHome();
  });
}
