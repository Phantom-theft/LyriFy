import { describe, expect, it } from 'vitest';
import { resolveExecutable } from '../src/services/resolve-executable.js';

describe('resolveExecutable', () => {
  it('returns null for empty command', () => {
    expect(resolveExecutable('')).toBeNull();
    expect(resolveExecutable('   ')).toBeNull();
  });

  it('returns absolute existing path as-is on this platform', () => {
    const nodePath = process.execPath;
    expect(resolveExecutable(nodePath)).toBe(nodePath);
  });

  it('finds node on PATH', () => {
    const resolved = resolveExecutable('node');
    expect(resolved).toBeTruthy();
    expect(resolved!.toLowerCase()).toContain('node');
  });
});
