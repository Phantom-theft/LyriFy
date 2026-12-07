import { createHmac, timingSafeEqual } from 'node:crypto';
import type { AudioJobResult } from '../models/audio-job.js';
import { unauthorized, validationError } from '../errors.js';

export type SignedDownloadParams = {
  jobId: string;
  expiresUnix: number;
  signature: string;
};

export type SignedDownloadServiceOptions = {
  secret: string;
  publicBaseUrl: string;
  ttlSeconds: number;
};

/**
 * HMAC-signed, short-lived download URLs for private MP3 artifacts.
 * Payload: v1|{jobId}|{expiresUnix}
 */
export class SignedDownloadService {
  private readonly secret: string;
  private readonly publicBaseUrl: string;
  private readonly ttlSeconds: number;

  constructor(options: SignedDownloadServiceOptions) {
    this.secret = options.secret;
    this.publicBaseUrl = options.publicBaseUrl.replace(/\/$/, '');
    this.ttlSeconds = Math.max(1, options.ttlSeconds);
  }

  get ttlMs(): number {
    return this.ttlSeconds * 1000;
  }

  mint(jobId: string, meta: {
    fileName: string;
    contentType?: string;
    byteSize: number;
  }): AudioJobResult {
    const expiresUnix = Math.floor(Date.now() / 1000) + this.ttlSeconds;
    const signature = this.sign(jobId, expiresUnix);
    const downloadUrl =
      `${this.publicBaseUrl}/v1/audio/download` +
      `?jobId=${encodeURIComponent(jobId)}` +
      `&expires=${expiresUnix}` +
      `&sig=${signature}`;

    return {
      downloadUrl,
      expiresAt: new Date(expiresUnix * 1000).toISOString(),
      fileName: meta.fileName,
      contentType: meta.contentType ?? 'audio/mpeg',
      byteSize: meta.byteSize,
    };
  }

  /**
   * Verifies signature + expiry. Does not check job/artifact existence.
   */
  verify(params: {
    jobId: string | undefined;
    expires: string | undefined;
    sig: string | undefined;
  }): SignedDownloadParams {
    const jobId = params.jobId?.trim() ?? '';
    const sig = params.sig?.trim() ?? '';
    const expiresRaw = params.expires?.trim() ?? '';

    if (!jobId || !sig || !expiresRaw) {
      throw validationError('Invalid download URL.');
    }

    if (!/^\d+$/.test(expiresRaw)) {
      throw unauthorized('Invalid download URL.');
    }

    const expiresUnix = Number(expiresRaw);
    if (!Number.isSafeInteger(expiresUnix) || expiresUnix <= 0) {
      throw unauthorized('Invalid download URL.');
    }

    const expected = this.sign(jobId, expiresUnix);
    if (!safeEqualHex(sig, expected)) {
      throw unauthorized('Invalid download URL.');
    }

    const nowUnix = Math.floor(Date.now() / 1000);
    if (expiresUnix < nowUnix) {
      throw unauthorized('Download URL has expired.');
    }

    return { jobId, expiresUnix, signature: expected };
  }

  private sign(jobId: string, expiresUnix: number): string {
    return createHmac('sha256', this.secret)
      .update(`v1|${jobId}|${expiresUnix}`)
      .digest('hex');
  }
}

function safeEqualHex(a: string, b: string): boolean {
  if (!/^[0-9a-f]+$/i.test(a) || !/^[0-9a-f]+$/i.test(b)) {
    return false;
  }
  if (a.length !== b.length) {
    return false;
  }
  try {
    return timingSafeEqual(
      Buffer.from(a, 'hex'),
      Buffer.from(b, 'hex'),
    );
  } catch {
    return false;
  }
}
