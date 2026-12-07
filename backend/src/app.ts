import Fastify, {
  type FastifyInstance,
  type FastifyError,
} from 'fastify';
import { type AppConfig, loadConfig } from './config.js';
import { ApiError, internalError } from './errors.js';
import { readAuthContext } from './middleware/auth.js';
import { registerAudioDownloadRoutes } from './routes/audio-download.js';
import { registerAudioJobRoutes } from './routes/audio-jobs.js';
import { registerHealthRoutes } from './routes/health.js';
import { registerHomeRoutes } from './routes/home.js';
import { registerLyricsRoutes } from './routes/lyrics.js';
import { registerMediaRoutes } from './routes/media.js';
import { registerSearchRoutes } from './routes/search.js';
import { HomeService } from './services/home-service.js';
import { createLyricsProvider } from './services/lyrics/create-lyrics-provider.js';
import { LyricsService } from './services/lyrics/lyrics-service.js';
import type { LyricsProvider } from './services/lyrics/lyrics-provider.js';
import {
  LocalAudioArtifactStore,
  type AudioArtifactStore,
} from './services/audio-artifact-store.js';
import { AudioJobPipelineWorker } from './services/audio-job-pipeline-worker.js';
import { AudioJobService } from './services/audio-job-service.js';
import { PrepareAudioJobWorker } from './services/audio-job-worker.js';
import { ConvertAudioJobWorker } from './services/convert-audio-job-worker.js';
import { DownloadPolicy } from './services/download-policy.js';
import { FfmpegClient } from './services/ffmpeg-client.js';
import { MediaService } from './services/media-service.js';
import type { ProcessRunner } from './services/process-runner.js';
import { SignedDownloadService } from './services/signed-download.js';
import { TempAudioStorage } from './services/temp-audio-storage.js';
import { YtDlpClient } from './services/yt-dlp-client.js';
import type { YtDlpRunner } from './services/yt-dlp-runner.js';

export type AppServices = {
  config: AppConfig;
  downloadPolicy: DownloadPolicy;
  mediaService: MediaService;
  homeService: HomeService;
  audioJobs: AudioJobService;
  lyrics: LyricsService;
  ytDlp: YtDlpClient;
  ffmpeg: FfmpegClient;
  storage: TempAudioStorage;
  artifacts: AudioArtifactStore;
  signer: SignedDownloadService;
};

export type CreateServicesOptions = {
  config?: AppConfig;
  ytDlpRunner?: YtDlpRunner;
  downloadRunner?: ProcessRunner;
  ffmpegRunner?: ProcessRunner;
  autoStartWorker?: boolean;
  /** When false, stop after M3.3 prepare stage (tests). Default true. */
  enableConversion?: boolean;
  /** Override lyrics provider (tests). Default from LYRICS_PROVIDER config. */
  lyricsProvider?: LyricsProvider;
};

export function createServices(
  options: CreateServicesOptions = {},
): AppServices {
  const config = options.config ?? loadConfig();
  const downloadPolicy = DownloadPolicy.fromConfig(config);
  const storage = new TempAudioStorage(config.audioTempDir);
  const signer = new SignedDownloadService({
    secret: config.audioUrlSigningSecret,
    publicBaseUrl: config.publicBaseUrl,
    ttlSeconds: config.audioDownloadTtlSeconds,
  });
  const artifacts = new LocalAudioArtifactStore(storage, signer);

  const ytDlp = new YtDlpClient({
    executable: config.ytDlpPath,
    timeoutMs: config.ytDlpTimeoutMs,
    runner: options.ytDlpRunner,
    downloadRunner: options.downloadRunner,
    downloadTimeoutMs: config.ytDlpDownloadTimeoutMs,
  });

  const ffmpeg = new FfmpegClient({
    executable: config.ffmpegPath,
    timeoutMs: config.ffmpegTimeoutMs,
    runner: options.ffmpegRunner,
  });

  const prepare = new PrepareAudioJobWorker(ytDlp);
  const convert =
    options.enableConversion === false
      ? null
      : new ConvertAudioJobWorker({
          ytDlp,
          ffmpeg,
          storage,
          downloadPolicy,
        });

  const worker = new AudioJobPipelineWorker(prepare, convert);
  const audioJobs = new AudioJobService({
    downloadPolicy,
    worker,
    storage,
    artifacts,
    signer,
    autoStartWorker: options.autoStartWorker ?? true,
  });

  const mediaService = new MediaService({
    downloadPolicy,
    ytDlp,
    cacheTtlMs: config.mediaCacheTtlMs,
  });

  const lyrics = new LyricsService({
    provider: options.lyricsProvider ?? createLyricsProvider(config),
    mediaService,
    timingOffsetMs: config.lyricsTimingOffsetMs,
  });

  const homeService = new HomeService({
    downloadPolicy,
    popularJsonPath: config.homePopularJsonPath || undefined,
  });

  return {
    config,
    downloadPolicy,
    ytDlp,
    ffmpeg,
    storage,
    artifacts,
    signer,
    mediaService,
    homeService,
    audioJobs,
    lyrics,
  };
}

export async function buildApp(
  services: AppServices = createServices(),
): Promise<FastifyInstance> {
  const app = Fastify({
    logger: services.config.nodeEnv !== 'test',
  });

  app.decorateRequest('auth', null);

  app.addHook('onRequest', async (request) => {
    (request as { auth?: ReturnType<typeof readAuthContext> }).auth =
      readAuthContext(request);
  });

  app.setErrorHandler((error: FastifyError | Error, _request, reply) => {
    if (error instanceof ApiError) {
      return reply.status(error.statusCode).send(error.toJSON());
    }

    const validationStatus =
      'validation' in error &&
      (error as { validation?: unknown }).validation != null
        ? 400
        : null;

    if (validationStatus != null) {
      return reply.status(400).send({
        code: 'validation',
        message: error.message || 'Invalid request.',
      });
    }

    const statusCode =
      'statusCode' in error && typeof error.statusCode === 'number'
        ? error.statusCode
        : 500;

    if (statusCode >= 500) {
      app.log.error(error);
      const safe = internalError();
      return reply.status(safe.statusCode).send(safe.toJSON());
    }

    return reply.status(statusCode).send({
      code: 'upstream',
      message: error.message || 'Request failed.',
    });
  });

  await registerHealthRoutes(app, services.config);
  await registerSearchRoutes(app, services.mediaService);
  await registerMediaRoutes(app, services.mediaService);
  await registerHomeRoutes(app, services.homeService);
  await registerLyricsRoutes(app, services.lyrics);
  await registerAudioJobRoutes(app, services.audioJobs);
  await registerAudioDownloadRoutes(app, services.audioJobs);

  return app;
}
