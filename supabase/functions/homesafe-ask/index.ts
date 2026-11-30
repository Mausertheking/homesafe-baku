// HomeSafe assistant proxy for the browser version (Supabase Edge Function).
// The Gemini key lives only here, as the secret HOMESAFE_GEMINI_API_KEY.
// Deploy: supabase functions deploy homesafe-ask --no-verify-jwt
import { createClient } from 'npm:@supabase/supabase-js@2.49.4';

import {
  BadRequest,
  buildSystemPrompt,
  finalizeAnswer,
  isEmergency,
  originAllowed,
  parseInput,
} from './logic.ts';

const MODEL = Deno.env.get('HOMESAFE_GEMINI_MODEL') ?? 'gemini-2.5-flash';
const PER_VISITOR_DAILY = 30;
const GLOBAL_DAILY = Number(Deno.env.get('HOMESAFE_GLOBAL_DAILY') ?? '400');

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false },
});

function cors(origin: string | null): Record<string, string> {
  return {
    'Access-Control-Allow-Origin': originAllowed(origin) ? origin! : 'null',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'content-type',
    'Vary': 'Origin',
  };
}

function json(body: unknown, status: number, origin: string | null): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', ...cors(origin) },
  });
}

/** Visitors are counted by a salted hash of their IP; the IP is never stored. */
async function visitorKey(req: Request): Promise<string> {
  const ip = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim() || 'unknown';
  const day = new Date().toISOString().slice(0, 10);
  const salt = Deno.env.get('HOMESAFE_IP_SALT') ?? 'homesafe';
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`${salt}:${day}:${ip}`));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('').slice(0, 32);
}

/** Atomic counters in Postgres (see supabase/migrations). */
async function bump(key: string): Promise<number> {
  const { data, error } = await db.rpc('homesafe_bump', { p_key: key });
  if (error) throw error;
  return data as number;
}

async function callGemini(system: string, text: string, photo: { mimeType: string; data: string } | null) {
  const key = Deno.env.get('HOMESAFE_GEMINI_API_KEY');
  if (!key) throw new Error('missing key');
  const parts: unknown[] = [{ text }];
  if (photo) parts.push({ inlineData: photo });
  const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: system }] },
      contents: [{ role: 'user', parts }],
      generationConfig: { temperature: 0.3, maxOutputTokens: 4096, thinkingConfig: { thinkingBudget: 1024 } },
    }),
  });
  if (!res.ok) throw new Error(`gemini ${res.status}`);
  const body = await res.json();
  return (body.candidates?.[0]?.content?.parts ?? []).map((p: { text?: string }) => p.text ?? '').join('');
}

Deno.serve(async (req) => {
  const origin = req.headers.get('origin');
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(origin) });
  // Only the HomeSafe website may use this proxy (and its Gemini quota).
  if (!originAllowed(origin)) return json({ error: 'forbidden' }, 403, origin);
  if (req.method !== 'POST') return json({ error: 'method' }, 405, origin);

  let input;
  try {
    input = parseInput(await req.json());
  } catch (e) {
    return json({ error: e instanceof BadRequest ? 'bad request' : 'invalid json' }, 400, origin);
  }

  // 1. Emergency messages never reach the AI.
  if (isEmergency(input.message)) {
    return json({ emergency: true, answer: null, mentionsEmergency: true }, 200, origin);
  }

  // 2. Limits: per visitor per day, and a global daily cap for the whole site.
  try {
    const day = new Date().toISOString().slice(0, 10);
    const [mine, all] = await Promise.all([bump(`v:${await visitorKey(req)}`), bump(`all:${day}`)]);
    if (mine > PER_VISITOR_DAILY || all > GLOBAL_DAILY) return json({ error: 'limit' }, 429, origin);
    // Now and then, drop counters older than two days.
    if (Math.random() < 0.02) db.rpc('homesafe_cleanup').then(() => {}, () => {});
  } catch (e) {
    console.error('rate limit unavailable', (e as Error).message);
    return json({ error: 'unavailable' }, 503, origin);
  }

  // 3. Ask Gemini with the HomeSafe system prompt.
  try {
    const raw = await callGemini(buildSystemPrompt(input), input.message, input.photo);
    const { emergency, answer, mentionsEmergency } = finalizeAnswer(raw, input.language);
    // Metadata only, never the message or answer.
    console.log(JSON.stringify({ event: 'answered', lang: input.language, len: input.message.length, photo: !!input.photo }));
    return json({ emergency, answer, mentionsEmergency }, 200, origin);
  } catch (e) {
    console.error('assistant failed', (e as Error).message);
    return json({ error: 'unavailable' }, 503, origin);
  }
});
