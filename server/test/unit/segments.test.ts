import { describe, expect, it } from 'vitest';
import { coverageRatio, unmappedSegments } from '../../src/domain/segments.js';

describe('ajratilmagan parchalar', () => {
  const text = 'Birinchi paragraf matni bu yerda.\n\nIkkinchi paragraf ham muhim.\n\nUchinchi paragraf qoldi.';

  it('bog‘lanmagan matn ko‘rinadi', () => {
    const spans = [{ start: 0, end: 32 }];
    const out = unmappedSegments(text, spans);
    expect(out.map((s) => s.text)).toEqual(['Ikkinchi paragraf ham muhim.', 'Uchinchi paragraf qoldi.']);
  });

  it('hamma joy qoplansa bo‘sh qaytadi', () => {
    expect(unmappedSegments(text, [{ start: 0, end: text.length }])).toEqual([]);
  });

  it('ustma-ust spanlar birlashtiriladi', () => {
    expect(coverageRatio(100, [{ start: 0, end: 60 }, { start: 30, end: 80 }])).toBeCloseTo(0.8);
  });

  it('qisqa bo‘shliqlar shovqin sifatida tashlanadi', () => {
    expect(unmappedSegments('abc\n\nqisqa', [{ start: 0, end: 3 }])).toEqual([]);
  });
});
