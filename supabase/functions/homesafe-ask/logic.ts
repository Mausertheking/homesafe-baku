// Pure logic of the browser-version assistant proxy. No Deno or Node APIs, so
// it runs in the Supabase Edge runtime and in the functions test suite.
// Mirrors functions/src/emergency.ts, prompt.ts and ask.ts (finalizeAnswer).
import { EMERGENCY_NUMBERS, KEYWORDS, OFF_TOPIC, PROMPT_SOURCE, RULE_REASONS } from './_generated.ts';

export type Language = 'az' | 'ru' | 'en';
export const LANGUAGES: Language[] = ['az', 'ru', 'en'];

// ---------------------------------------------------------------- emergency
const LETTERS: Record<string, string> = { 'ə': 'e', 'ı': 'i', 'ğ': 'g', 'ö': 'o', 'ü': 'u', 'ç': 'c', 'ş': 's', 'ё': 'е' };

export function fold(input: string): string {
  let out = '';
  for (const ch of input.toLowerCase()) out += LETTERS[ch] ?? ch;
  return out.replace(/[̀-ͯ]/g, '').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
}

const PHRASES = [...new Set(Object.values(KEYWORDS.phrases).flat().map((p) => fold(p)))].filter(Boolean);
const COMBOS = KEYWORDS.combos.map((c) => c.groups.map((g) => g.map((p) => fold(p))));

export function isEmergency(message: string): boolean {
  const text = ' ' + fold(message);
  if (text.trim() === '') return false;
  const has = (phrase: string) => text.includes(' ' + phrase);
  return PHRASES.some(has) || COMBOS.some((groups) => groups.every((g) => g.some(has)));
}

// ---------------------------------------------------------------- input
export interface AskInput {
  message: string;
  language: Language;
  photo: { mimeType: string; data: string } | null;
  profile: Record<string, string>;
  latestCheck: { check: string; level: string; matchedRuleIds: string[]; date: string } | null;
}

export class BadRequest extends Error {}

const MAX_MESSAGE = 2000;
const MAX_PHOTO_BYTES = 4 * 1024 * 1024;
const PHOTO_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
const PROFILE_KEYS = ['role', 'district', 'buildingAgeBand', 'heatingType', 'heaterLocation', 'hasCoAlarm'];
const SAFE_VALUE = /^[a-z0-9_]{1,40}$/;

/** Validates the request. Only short enum-like profile values pass through. */
export function parseInput(body: unknown): AskInput {
  const d = (body ?? {}) as Record<string, unknown>;
  const message = typeof d.message === 'string' ? d.message.trim() : '';
  if (!message || message.length > MAX_MESSAGE) throw new BadRequest('message');
  const language = LANGUAGES.includes(d.language as Language) ? (d.language as Language) : 'az';

  let photo: AskInput['photo'] = null;
  if (d.photo != null) {
    const p = d.photo as Record<string, unknown>;
    if (typeof p.data !== 'string' || typeof p.mimeType !== 'string' || !PHOTO_TYPES.includes(p.mimeType)) {
      throw new BadRequest('photo');
    }
    if ((p.data.length * 3) / 4 > MAX_PHOTO_BYTES) throw new BadRequest('photo size');
    photo = { mimeType: p.mimeType, data: p.data };
  }

  const rawProfile = (d.profile ?? {}) as Record<string, unknown>;
  const profile: Record<string, string> = {};
  for (const k of PROFILE_KEYS) {
    const v = rawProfile[k];
    profile[k] = typeof v === 'string' && SAFE_VALUE.test(v) ? v : 'unknown';
  }

  let latestCheck: AskInput['latestCheck'] = null;
  const c = d.latestCheck as Record<string, unknown> | undefined;
  if (c && typeof c === 'object') {
    const ids = Array.isArray(c.matchedRuleIds) ? c.matchedRuleIds.filter((x) => typeof x === 'string' && x in RULE_REASONS) : [];
    latestCheck = {
      check: c.check === 'damp_mold' ? 'damp_mold' : 'gas_co',
      level: ['red', 'amber', 'green'].includes(c.level as string) ? (c.level as string) : 'green',
      matchedRuleIds: ids as string[],
      date: typeof c.date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(c.date) ? c.date : '',
    };
  }
  return { message, language, photo, profile, latestCheck };
}

// ---------------------------------------------------------------- prompt
const MARKER = '=== PROMPT ===';
const PLACEHOLDERS = ['CURRENT_DATE', 'LANGUAGE', 'EMERGENCY_NUMBERS', 'HOME_PROFILE', 'LATEST_CHECK', 'RELEVANT_RULES', 'LEGAL_TOPICS'];
const LANGUAGE_NAMES: Record<Language, string> = { az: 'Azerbaijani (Azərbaycan dili)', ru: 'Russian (русский)', en: 'English' };

export function promptTemplate(): string {
  const i = PROMPT_SOURCE.indexOf(MARKER);
  return (i >= 0 ? PROMPT_SOURCE.slice(i + MARKER.length) : PROMPT_SOURCE).trim();
}

export function buildSystemPrompt(input: AskInput, now = new Date()): string {
  const matched = new Set(input.latestCheck?.matchedRuleIds ?? []);
  const relevant = Object.entries(RULE_REASONS)
    .filter(([id, r]) => matched.has(id) || r.level === 'red')
    .map(([id, r]) => `- ${id} [${r.level}${r.reviewed ? '' : ', unreviewed'}]: ${r.reason}`)
    .join('\n');
  const values: Record<string, string> = {
    CURRENT_DATE: now.toISOString().slice(0, 10),
    LANGUAGE: LANGUAGE_NAMES[input.language],
    EMERGENCY_NUMBERS,
    HOME_PROFILE: JSON.stringify(input.profile),
    LATEST_CHECK: input.latestCheck ? JSON.stringify(input.latestCheck) : 'No check saved yet.',
    RELEVANT_RULES: relevant || 'None.',
    // The browser version has no lawyer-reviewed topics yet.
    LEGAL_TOPICS: 'No reviewed legal topics yet. Do not answer legal details; suggest asking a lawyer.',
  };
  const template = promptTemplate();
  const found = new Set([...template.matchAll(/\{\{([A-Z_]+)\}\}/g)].map((m) => m[1]));
  for (const p of PLACEHOLDERS) if (!found.has(p)) throw new Error(`prompt is missing {{${p}}}`);
  return template.replace(/\{\{([A-Z_]+)\}\}/g, (_, k: string) => values[k] ?? '');
}

// ---------------------------------------------------------------- answer
const EMERGENCY_TAG = '[[EMERGENCY]]';
const OFF_TOPIC_TAG = '[[OFF_TOPIC]]';

export function toPlainText(text: string): string {
  return text
    .replace(/\*\*(.+?)\*\*/g, '$1')
    .replace(/__(.+?)__/g, '$1')
    .replace(/^#{1,6}\s+/gm, '')
    .replace(/^\s*[*-]\s+/gm, '• ')
    .replace(/`([^`]+)`/g, '$1')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

/** Off-topic answers are replaced by a fixed, translated refusal. */
export function finalizeAnswer(raw: string, lang: Language) {
  if (raw.includes(OFF_TOPIC_TAG) || raw.trim() === '') {
    return { emergency: false, answer: OFF_TOPIC[lang], mentionsEmergency: false, offTopic: true };
  }
  return {
    emergency: false,
    answer: toPlainText(raw.replaceAll(EMERGENCY_TAG, '')),
    mentionsEmergency: raw.includes(EMERGENCY_TAG),
    offTopic: false,
  };
}

// ---------------------------------------------------------------- origins
export const ALLOWED_ORIGINS = [
  'https://mausertheking.github.io',
  'http://localhost:4960',
];

export function originAllowed(origin: string | null): boolean {
  return origin != null && ALLOWED_ORIGINS.includes(origin);
}
