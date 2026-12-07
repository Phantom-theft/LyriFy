import type { FastifyInstance } from 'fastify';
import { validationError } from '../errors.js';
import { requireAuthHook } from '../middleware/auth.js';
import { CreateAudioJobBodySchema } from '../models/audio-job.js';
import type { AudioJobService } from '../services/audio-job-service.js';

export async function registerAudioJobRoutes(
  app: FastifyInstance,
  audioJobs: AudioJobService,
): Promise<void> {
  app.post<{ Params: { id: string } }>(
    '/v1/media/:id/audio-jobs',
    { preHandler: requireAuthHook },
    async (request) => {
      const mediaId = request.params.id?.trim();
      if (!mediaId) {
        throw validationError('Media id is required.');
      }

      const body = CreateAudioJobBodySchema.safeParse(request.body ?? {});
      if (!body.success) {
        throw validationError('Invalid audio job request.', {
          issues: body.error.issues.map((issue) => ({
            path: issue.path.join('.'),
            message: issue.message,
          })),
        });
      }

      return audioJobs.createJob(mediaId, body.data.format);
    },
  );

  app.get<{ Params: { id: string } }>(
    '/v1/audio-jobs/:id',
    { preHandler: requireAuthHook },
    async (request) => {
      const jobId = request.params.id?.trim();
      if (!jobId) {
        throw validationError('Job id is required.');
      }
      return audioJobs.getJob(jobId);
    },
  );

  app.post<{ Params: { id: string } }>(
    '/v1/audio-jobs/:id/cancel',
    { preHandler: requireAuthHook },
    async (request) => {
      const jobId = request.params.id?.trim();
      if (!jobId) {
        throw validationError('Job id is required.');
      }
      return audioJobs.cancelJob(jobId);
    },
  );
}
