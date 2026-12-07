import { z } from 'zod';

/** Matches Flutter `AudioJob` / `HttpMediaRepository` JSON contract. */

export const AudioJobStatusSchema = z.enum([
  'queued',
  'processing',
  'ready',
  'failed',
  'cancelled',
]);

/**
 * Internal pipeline stage.
 * M3.5 ends at `done` with status `ready` and a short-lived signed download URL.
 */
export const AudioJobStageSchema = z.enum([
  'created',
  'validating',
  'awaiting_conversion',
  'converting',
  'completed',
  'uploading',
  'done',
]);

export const AudioJobResultSchema = z.object({
  downloadUrl: z.string().url(),
  expiresAt: z.string().datetime(),
  fileName: z.string(),
  contentType: z.string(),
  byteSize: z.number().int().nonnegative(),
});

export const AudioJobSchema = z.object({
  jobId: z.string().min(1),
  mediaId: z.string().min(1),
  status: AudioJobStatusSchema,
  progress: z.number().min(0).max(1).default(0),
  error: z.string().nullable().optional(),
  result: AudioJobResultSchema.nullable().optional(),
  createdAt: z.string().datetime().optional(),
  updatedAt: z.string().datetime().optional(),
  stage: AudioJobStageSchema.optional(),
});

export const CreateAudioJobBodySchema = z.object({
  format: z.enum(['mp3']).default('mp3'),
});

export type AudioJobStatus = z.infer<typeof AudioJobStatusSchema>;
export type AudioJobStage = z.infer<typeof AudioJobStageSchema>;
export type AudioJobResult = z.infer<typeof AudioJobResultSchema>;
export type AudioJob = z.infer<typeof AudioJobSchema>;
export type CreateAudioJobBody = z.infer<typeof CreateAudioJobBodySchema>;
