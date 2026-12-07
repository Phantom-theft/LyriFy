import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { mkdir, writeFile, rm } from 'node:fs/promises';
import { join } from 'node:path';
import type { FastifyInstance } from 'fastify';
import { buildApp, createServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { HomeService } from '../src/services/home-service.js';
import { DownloadPolicy } from '../src/services/download-policy.js';
import { createMockYtDlpRunner } from './helpers/mock-yt-dlp.js';

describe('GET /v1/home', () => {
  let app: FastifyInstance;

  beforeAll(async () => {
    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_POLICY: 'authenticated',
      DOWNLOAD_ALLOWLIST: '',
      HOME_POPULAR_JSON: '',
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

  it('returns popular, recommended, and recent arrays', async () => {
    const response = await app.inject({ method: 'GET', url: '/v1/home' });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(Array.isArray(body.popular)).toBe(true);
    expect(Array.isArray(body.recommended)).toBe(true);
    expect(Array.isArray(body.recent)).toBe(true);
    expect(body.popular.length).toBeGreaterThan(0);
    expect(body.recommended.length).toBeGreaterThan(0);
    // Server does not own device history.
    expect(body.recent).toEqual([]);
  });

  it('popular items are valid MediaItem song objects', async () => {
    const response = await app.inject({ method: 'GET', url: '/v1/home' });
    const { popular } = response.json();
    const item = popular[0];
    expect(item.id).toBeTruthy();
    expect(typeof item.title).toBe('string');
    expect(typeof item.artist).toBe('string');
    expect(typeof item.thumbnailUrl).toBe('string');
    expect(item.sourceType).toBe('youtube');
    expect(item.playback?.mode).toBe('youtube_iframe');
    expect(item.playback?.youtubeVideoId).toBe(item.id);
    expect(typeof item.download?.allowed).toBe('boolean');
  });

  it('recommended list is valid and not empty', async () => {
    const response = await app.inject({ method: 'GET', url: '/v1/home' });
    const { recommended } = response.json();
    expect(recommended.length).toBeGreaterThan(0);
    for (const item of recommended) {
      expect(item.id).toBeTruthy();
      expect(item.playback?.youtubeVideoId).toBe(item.id);
    }
  });

  it('empty recent history works (server recent always empty)', async () => {
    const response = await app.inject({ method: 'GET', url: '/v1/home' });
    expect(response.json().recent).toEqual([]);
  });
});

describe('HomeService catalog override', () => {
  const tempDir = join(process.cwd(), '.data', 'home-test');

  afterAll(async () => {
    await rm(tempDir, { recursive: true, force: true });
  });

  it('loads popular from HOME_POPULAR_JSON when valid', async () => {
    await mkdir(tempDir, { recursive: true });
    const path = join(tempDir, 'popular.json');
    await writeFile(
      path,
      JSON.stringify([
        {
          id: 'customVideo1',
          title: 'Custom Hit',
          artist: 'Test Artist',
          thumbnailUrl: 'https://example.com/a.jpg',
          durationSeconds: 120,
        },
      ]),
      'utf8',
    );

    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_POLICY: 'authenticated',
    });
    const policy = DownloadPolicy.fromConfig(config);
    const home = new HomeService({
      downloadPolicy: policy,
      popularJsonPath: path,
    });
    const feed = await home.getHome();
    expect(feed.popular).toHaveLength(1);
    expect(feed.popular[0].id).toBe('customVideo1');
    expect(feed.popular[0].title).toBe('Custom Hit');
    expect(feed.recent).toEqual([]);
  });

  it('falls back safely when popular JSON is malformed', async () => {
    await mkdir(tempDir, { recursive: true });
    const path = join(tempDir, 'bad.json');
    await writeFile(path, '{not-json', 'utf8');

    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_POLICY: 'authenticated',
    });
    const policy = DownloadPolicy.fromConfig(config);
    const home = new HomeService({
      downloadPolicy: policy,
      popularJsonPath: path,
    });
    const feed = await home.getHome();
    expect(feed.popular.length).toBeGreaterThan(0);
    expect(feed.recommended.length).toBeGreaterThan(0);
  });
});
