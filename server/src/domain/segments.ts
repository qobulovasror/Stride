export interface Span { start: number; end: number }
export interface UnmappedSegment { start: number; end: number; text: string }

/**
 * Ajratilmay qolgan matn parchalari DETERMINISTIK hisoblanadi — AI aytganiga tayanmaydi.
 * Shu sababli foydali paragraf "jim" yo'qolmaydi.
 */
export function unmappedSegments(text: string, spans: Span[], minChars = 12): UnmappedSegment[] {
  const clean = spans
    .filter((s) => Number.isFinite(s.start) && Number.isFinite(s.end) && s.end > s.start)
    .map((s) => ({ start: Math.max(0, Math.min(s.start, text.length)), end: Math.max(0, Math.min(s.end, text.length)) }))
    .sort((a, b) => a.start - b.start);

  const merged: Span[] = [];
  for (const s of clean) {
    const last = merged.at(-1);
    if (last && s.start <= last.end) last.end = Math.max(last.end, s.end);
    else merged.push({ ...s });
  }

  const out: UnmappedSegment[] = [];
  let cursor = 0;
  for (const s of merged) {
    if (s.start > cursor) push(cursor, s.start);
    cursor = Math.max(cursor, s.end);
  }
  if (cursor < text.length) push(cursor, text.length);
  return out;

  function push(start: number, end: number) {
    const raw = text.slice(start, end);
    // Bo'sh qatorlar bilan ajratilgan bo'laklarga bo'lamiz.
    let idx = start;
    for (const chunk of raw.split(/\n{2,}/)) {
      const trimmed = chunk.trim();
      if (trimmed.length >= minChars) {
        const off = chunk.indexOf(trimmed);
        out.push({ start: idx + off, end: idx + off + trimmed.length, text: trimmed });
      }
      idx += chunk.length + 2;
    }
  }
}

/** Qamrov foizi — importda qancha matn obyektga bog'landi. */
export function coverageRatio(textLength: number, spans: Span[]): number {
  if (textLength === 0) return 1;
  const merged: Span[] = [];
  for (const s of [...spans].sort((a, b) => a.start - b.start)) {
    const last = merged.at(-1);
    if (last && s.start <= last.end) last.end = Math.max(last.end, s.end);
    else merged.push({ ...s });
  }
  const covered = merged.reduce((sum, s) => sum + Math.max(0, s.end - s.start), 0);
  return Math.min(1, covered / textLength);
}
