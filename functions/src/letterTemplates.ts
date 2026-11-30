import { readSharedJson, type Language } from './shared.js';

/**
 * Default letter templates. Seeded into Firestore letterTemplates/{problemId}
 * (scripts/seed.ts); generateLetter reads Firestore first and falls back to
 * these. They make NO legal claims and cite no laws on purpose.
 * TODO(lawyer): review wording in all three languages; add law references
 * only after review.
 *
 * Placeholders: {{recipient}} {{name}} {{address}} {{date}} {{description}}
 * {{sinceLine}} {{subject}} {{problem}} {{request}}
 */
export interface LetterTemplate {
  subject: Record<Language, string>;
  problem: Record<Language, string>;
  request: Record<Language, string>;
  reviewed: boolean;
}

interface LettersFile {
  body: Record<Language, string>;
  sinceLine: Record<Language, string>;
  recipients: Record<string, Record<Language, string>>;
  templates: Record<string, LetterTemplate>;
}

// Templates live in shared/letters.json so the browser edition of the app
// fills exactly the same letters (see tool/sync_shared.sh).
const LETTERS = readSharedJson<LettersFile>('letters.json');
export const LETTER_BODY = LETTERS.body;
export const SINCE_LINE = LETTERS.sinceLine;
export const RECIPIENTS = LETTERS.recipients;
export const LETTER_TEMPLATES = LETTERS.templates;

export interface LetterDetails {
  name: string;
  address: string;
  recipientName?: string;
  description: string;
  since?: string;
}

/** Fills a template. Pure, so it is unit-tested. User text is inserted as-is. */
export function fillLetter(
  template: LetterTemplate,
  lang: Language,
  recipient: string,
  details: LetterDetails,
  date: string,
): string {
  const values: Record<string, string> = {
    recipient: details.recipientName?.trim() || RECIPIENTS[recipient]?.[lang] || RECIPIENTS.other[lang],
    name: details.name.trim(),
    address: details.address.trim(),
    date,
    subject: template.subject[lang],
    problem: template.problem[lang],
    request: template.request[lang],
    description: details.description.trim(),
    sinceLine: details.since?.trim() ? SINCE_LINE[lang].replace('{{since}}', details.since.trim()) : '',
  };
  // Single pass, so user text containing "{{...}}" is never re-expanded.
  return LETTER_BODY[lang]
    .replace(/\{\{(\w+)\}\}/g, (_, key: string) => values[key] ?? '')
    .replace(/\n{3,}/g, '\n\n');
}
