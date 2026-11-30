import { describe, expect, it } from 'vitest';

import {
  buildSystemPrompt,
  finalizeAnswer,
  isEmergency,
  originAllowed,
  parseInput,
} from '../../supabase/functions/homesafe-ask/logic.ts';
import { readSharedJson } from '../src/shared.js';

/** The browser-version proxy must behave exactly like the Firebase function. */
describe('browser-version assistant proxy (supabase/functions/homesafe-ask)', () => {
  const { cases } = readSharedJson<{ cases: { text: string; emergency: boolean }[] }>('emergency_keyword_cases.json');
  for (const c of cases) {
    it(`emergency "${c.text}" -> ${c.emergency}`, () => expect(isEmergency(c.text)).toBe(c.emergency));
  }

  it('cleans input: only enum-like profile values, known rule ids, bounded message', () => {
    const input = parseInput({
      message: '  Is my boiler ok?  ',
      language: 'ru',
      profile: { heatingType: 'gas_boiler', district: 'Robert"); DROP TABLE', role: 'renter', extra: 'x' },
      latestCheck: { check: 'gas_co', level: 'red', matchedRuleIds: ['co-no-flue', 'made-up'], date: '2026-11-30' },
    });
    expect(input.message).toBe('Is my boiler ok?');
    expect(input.language).toBe('ru');
    expect(input.profile.heatingType).toBe('gas_boiler');
    expect(input.profile.district).toBe('unknown');
    expect(input.profile).not.toHaveProperty('extra');
    expect(input.latestCheck?.matchedRuleIds).toEqual(['co-no-flue']);
    expect(() => parseInput({ message: '' })).toThrow();
    expect(() => parseInput({ message: 'x'.repeat(2001) })).toThrow();
    expect(() => parseInput({ message: 'hi', photo: { mimeType: 'text/html', data: 'x' } })).toThrow();
  });

  it('fills every placeholder of the real system prompt', () => {
    const prompt = buildSystemPrompt(parseInput({ message: 'hi', language: 'az', profile: { heatingType: 'gas_boiler' } }));
    expect(prompt).not.toMatch(/\{\{[A-Z_]+\}\}/);
    expect(prompt).toContain('Azerbaijani');
    expect(prompt).toContain('gas_boiler');
    expect(prompt).toContain('[[OFF_TOPIC]]');
  });

  it('replaces off-topic output with the fixed refusal and strips Markdown', () => {
    expect(finalizeAnswer('[[OFF_TOPIC]] def f(): pass', 'en').answer).toMatch(/only help with home safety/);
    expect(finalizeAnswer('[[OFF_TOPIC]]', 'az').answer).toMatch(/yalnız evdə təhlükəsizlik/);
    expect(finalizeAnswer('[[EMERGENCY]]\n1. **Leave** now', 'en')).toMatchObject({ answer: '1. Leave now', mentionsEmergency: true });
  });

  it('only the HomeSafe website may call it', () => {
    expect(originAllowed('https://mausertheking.github.io')).toBe(true);
    expect(originAllowed('https://evil.example')).toBe(false);
    expect(originAllowed(null)).toBe(false);
  });
});
