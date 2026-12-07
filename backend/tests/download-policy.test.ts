import { describe, expect, it } from 'vitest';
import { DownloadAllowlist } from '../src/services/allowlist.js';
import {
  DownloadPolicy,
  isWellFormedMediaId,
} from '../src/services/download-policy.js';

describe('DownloadPolicy', () => {
  it('authenticated mode allows well-formed ids without allowlist', () => {
    const policy = new DownloadPolicy({
      mode: 'authenticated',
      allowlist: new DownloadAllowlist([]),
    });
    expect(policy.isAllowed('dQw4w9WgXcQ')).toBe(true);
    expect(policy.isAllowed('allowed_media_1')).toBe(true);
    expect(policy.reasonFor('dQw4w9WgXcQ')).toMatch(/authenticated/i);
  });

  it('authenticated mode rejects malformed and denylisted ids', () => {
    const policy = new DownloadPolicy({
      mode: 'authenticated',
      allowlist: new DownloadAllowlist([]),
      denylist: ['blocked_video'],
    });
    expect(policy.isAllowed('ab')).toBe(false);
    expect(policy.isAllowed('../evil')).toBe(false);
    expect(policy.isAllowed('blocked_video')).toBe(false);
    expect(policy.reasonFor('blocked_video')).toMatch(/blocked/i);
  });

  it('allowlist mode denies by default and only allows listed ids', () => {
    const policy = new DownloadPolicy({
      mode: 'allowlist',
      allowlist: new DownloadAllowlist(['allowed_media_1']),
    });
    expect(policy.isAllowed('allowed_media_1')).toBe(true);
    expect(policy.isAllowed('other_media_xx')).toBe(false);
  });

  it('isWellFormedMediaId accepts typical youtube ids', () => {
    expect(isWellFormedMediaId('dQw4w9WgXcQ')).toBe(true);
    expect(isWellFormedMediaId('a')).toBe(false);
    expect(isWellFormedMediaId('')).toBe(false);
  });
});
