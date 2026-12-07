import type { FastifyReply, FastifyRequest } from 'fastify';
import { unauthorized } from '../errors.js';

/**
 * Optional Bearer token extraction.
 *
 * Flutter continues to use Supabase Auth. Full JWT verification can use
 * SUPABASE_JWT_SECRET later. M3.3 requires a Bearer token to be present for
 * audio-job routes (deny anonymous job creation).
 */
export type AuthContext = {
  authorizationHeader: string | null;
  bearerToken: string | null;
};

export function readAuthContext(request: FastifyRequest): AuthContext {
  const header = request.headers.authorization;
  if (!header || typeof header !== 'string') {
    return { authorizationHeader: null, bearerToken: null };
  }

  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return {
    authorizationHeader: header,
    bearerToken: match?.[1]?.trim() || null,
  };
}

export function getRequestAuth(request: FastifyRequest): AuthContext {
  const decorated = (request as { auth?: AuthContext }).auth;
  return decorated ?? readAuthContext(request);
}

/** Require a non-empty Bearer token (scaffold auth gate for audio jobs). */
export function requireBearerToken(request: FastifyRequest): string {
  const auth = getRequestAuth(request);
  if (!auth.bearerToken) {
    throw unauthorized('Authentication required.');
  }
  return auth.bearerToken;
}

export async function requireAuthHook(
  request: FastifyRequest,
  _reply: FastifyReply,
): Promise<void> {
  requireBearerToken(request);
}
