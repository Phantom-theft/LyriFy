import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp, createServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { createMockYtDlpRunner } from './helpers/mock-yt-dlp.js';

describe('GET /health', () => {
  let app: FastifyInstance;

  beforeAll(async () => {
    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_ALLOWLIST: '',
    });
    app = await buildApp(
      createServices({
        config,
        ytDlpRunner: createMockYtDlpRunner(),
      }),
    );
    await app.ready();
  });

  afterAll(async () => {
    await app.close();
  });

  it('returns ok scaffold status', async () => {
    const response = await app.inject({ method: 'GET', url: '/health' });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.status).toBe('ok');
    expect(body.service).toBe('lyrify-media-api');
  });
});
