/**
 * Stable API error codes consumed by Flutter HttpMediaRepository.
 * Never leak worker commands, file paths, or secrets in messages.
 */
export type ApiErrorCode =
  | 'validation'
  | 'not_found'
  | 'not_downloadable'
  | 'not_implemented'
  | 'extraction_failed'
  | 'conversion_failed'
  | 'job_not_found'
  | 'job_cancelled'
  | 'rate_limited'
  | 'unauthorized'
  | 'forbidden'
  | 'upstream'
  | 'internal';

export class ApiError extends Error {
  readonly code: ApiErrorCode;
  readonly statusCode: number;
  readonly details?: Record<string, unknown>;

  constructor(
    code: ApiErrorCode,
    message: string,
    statusCode: number,
    details?: Record<string, unknown>,
  ) {
    super(message);
    this.name = 'ApiError';
    this.code = code;
    this.statusCode = statusCode;
    this.details = details;
  }

  toJSON() {
    return {
      code: this.code,
      message: this.message,
      ...(this.details ? { details: this.details } : {}),
    };
  }
}

export function validationError(
  message: string,
  details?: Record<string, unknown>,
): ApiError {
  return new ApiError('validation', message, 400, details);
}

export function notFound(message = 'Media not found.'): ApiError {
  return new ApiError('not_found', message, 404);
}

export function jobNotFound(message = 'Audio job not found.'): ApiError {
  return new ApiError('job_not_found', message, 404);
}

export function notDownloadable(
  message = 'This media is not available for download.',
  reason?: string,
): ApiError {
  return new ApiError('not_downloadable', message, 403, reason ? { reason } : undefined);
}

export function notImplemented(
  message = 'This endpoint is not implemented yet.',
): ApiError {
  return new ApiError('not_implemented', message, 501);
}

export function extractionFailed(
  message = 'Audio extraction failed.',
): ApiError {
  return new ApiError('extraction_failed', message, 502);
}

export function conversionFailed(
  message = 'MP3 conversion failed.',
): ApiError {
  return new ApiError('conversion_failed', message, 502);
}

export function jobCancelled(message = 'Audio job was cancelled.'): ApiError {
  return new ApiError('job_cancelled', message, 409);
}

export function rateLimited(
  message = 'Too many requests. Try again later.',
): ApiError {
  return new ApiError('rate_limited', message, 429);
}

export function unauthorized(
  message = 'Authentication required.',
): ApiError {
  return new ApiError('unauthorized', message, 401);
}

export function forbidden(
  message = 'Access denied.',
): ApiError {
  return new ApiError('forbidden', message, 403);
}

export function upstream(
  message = 'Upstream media worker failed.',
): ApiError {
  return new ApiError('upstream', message, 502);
}

export function internalError(
  message = 'Internal server error.',
): ApiError {
  return new ApiError('internal', message, 500);
}
