import { describe, expect, it } from 'vitest';
import { DownloadAllowlist } from '../src/services/allowlist.js';

describe('DownloadAllowlist', () => {
  it('denies by default', () => {
    const allowlist = new DownloadAllowlist([]);
    expect(allowlist.isAllowed('anything')).toBe(false);
  });

  it('allows only configured ids', () => {
    const allowlist = new DownloadAllowlist(['a', 'b']);
    expect(allowlist.isAllowed('a')).toBe(true);
    expect(allowlist.isAllowed('b')).toBe(true);
    expect(allowlist.isAllowed('c')).toBe(false);
  });
});
