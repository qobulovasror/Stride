import { describe, expect, it } from 'vitest';
import { planExtraction } from '../../src/ai/schemas.js';

/** R4 regressiyasi: amalning bosqichga bog'lanishi parse'dan o'tishi kerak. */
describe('import sxemasi bosqich bog‘lanishini saqlaydi', () => {
  const action = {
    stableKey: 'oylik-mashq',
    phaseKey: 'month2',
    title: 'Ikkinchi oy mashqi',
    domain: 'exercise',
    scheduleRule: { kind: 'daily', time: '07:00' },
    sourceSpan: { start: 0, end: 10 },
    confidence: 'from_text',
  };

  it('phaseKey parse natijasida qoladi', () => {
    const parsed = planExtraction.parse({ actions: [action], knowledge: [], sources: [] });
    expect(parsed.actions[0]!.phaseKey).toBe('month2');
  });

  it('phaseKey ixtiyoriy — bo‘lmasa ham parse o‘tadi', () => {
    const { phaseKey, ...noPhase } = action;
    void phaseKey;
    const parsed = planExtraction.parse({ actions: [noPhase], knowledge: [], sources: [] });
    expect(parsed.actions[0]!.phaseKey).toBeUndefined();
  });

  it('provayder JSON sxemasida ham phaseKey bor', async () => {
    const { planExtractionJsonSchema } = await import('../../src/ai/schemas.js');
    const props = (planExtractionJsonSchema.schema.properties as Record<string, { items?: { properties?: Record<string, unknown> } }>);
    expect(props.actions?.items?.properties).toHaveProperty('phaseKey');
  });
});
