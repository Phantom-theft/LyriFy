import type { FastifyInstance } from 'fastify';
import type { AppConfig } from '../config.js';

export async function registerHealthRoutes(
  app: FastifyInstance,
  config: AppConfig,
): Promise<void> {
  app.get('/health', async () => {
    return {
      status: 'ok',
      service: 'lyrify-media-api',
      version: '0.12.0-m4.5',
      stage: 'production-readiness',
      env: config.nodeEnv,
    };
  });
}
