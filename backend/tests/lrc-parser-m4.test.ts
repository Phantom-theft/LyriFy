import { describe, expect, it } from 'vitest';
import { parseLrc } from '../src/services/lyrics/lrc-parser.js';

describe('M4.4 LRC parser', () => {
  it('applies [offset:] once and skips metadata tags', () => {
    const result = parseLrc(`
[ar:Artist]
[ti:Title]
[al:Album]
[by:Someone]
[offset:1000]
[00:01.00]First
[00:02.00]Second
`);
    expect(result.offsetMs).toBe(1000);
    expect(result.syncedLines).toHaveLength(2);
    expect(result.syncedLines[0]?.startMs).toBe(2000);
    expect(result.syncedLines[1]?.startMs).toBe(3000);
    expect(result.syncedLines[0]?.endMs).toBe(3000);
  });

  it('merges duplicate timestamps and drops empty lines', () => {
    const result = parseLrc(`
[00:01.00]Hello
[00:01.00]World
[00:02.00]
[00:03.00]Keep
`);
    expect(result.syncedLines.map((l) => l.text)).toEqual([
      'Hello / World',
      'Keep',
    ]);
    expect(result.syncedLines[0]?.startMs).toBe(1000);
    expect(result.syncedLines[1]?.startMs).toBe(3000);
  });

  it('sorts out-of-order timestamps', () => {
    const result = parseLrc(`
[00:05.00]Later
[00:01.00]Earlier
`);
    expect(result.syncedLines[0]?.text).toBe('Earlier');
    expect(result.syncedLines[1]?.text).toBe('Later');
    expect(result.syncedLines[0]?.endMs).toBe(5000);
  });

  it('ignores malformed timestamps without crashing', () => {
    const result = parseLrc(`
[99:99.00]bad
[ab:cd]nope
[00:01.50]ok
`);
    expect(result.syncedLines).toHaveLength(1);
    expect(result.syncedLines[0]?.text).toBe('ok');
    expect(result.syncedLines[0]?.startMs).toBe(1500);
  });

  it('keeps very short lines', () => {
    const result = parseLrc(`[00:01.00]A\n[00:02.00]B\n`);
    expect(result.syncedLines.map((l) => l.text)).toEqual(['A', 'B']);
  });
});
