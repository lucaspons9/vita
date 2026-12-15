// Hosted food AI. Logging meals (voice or text) needs AI features, unlocked one of two ways:
// - the subscription (verified StoreKit 2 transaction): Vita's OpenAI key, with a daily fair-use cap;
// - the user's own OpenAI key ("openai_key"): used for that one request only, never stored or logged, no cap
//   (their account pays). OpenAI rejecting it answers 401 invalid_key; out of credit, 402 key_quota.
// Everyone else gets 402 pro_required.
// Voice: the app uploads the recorded audio (base64 m4a); it's transcribed with OpenAI and never stored.
// Estimating one saved dish ("purpose": "dish", a short name) is free for everyone, FREE_DISH_DAILY a day.
import { createClient } from "npm:@supabase/supabase-js@2";
import { Environment, SignedDataVerifier } from "npm:@apple/app-store-server-library@1.6.0";
import { Buffer } from "node:buffer";
import { APPLE_ROOT_CA_G3 } from "./apple_root.ts";

const env = (k: string, d = "") => Deno.env.get(k) ?? d;
const PRO_DAILY_LOGS = Number(env("PRO_DAILY_LOGS", "60"));
const FREE_DISH_DAILY = Number(env("FREE_DISH_DAILY", "30"));
const DISH_MAX_CHARS = 60;
const PRO_PRODUCT_ID = env("PRO_PRODUCT_ID", "com.lucaspons.vita.pro.monthly");
const BUNDLE_ID = env("APP_BUNDLE_ID", "com.lucaspons.vita");
const APP_APPLE_ID = env("APP_APPLE_ID");
const ALLOW_XCODE_PURCHASES = env("ALLOW_XCODE_PURCHASES") === "true";
const OPENAI_BASE_URL = env("OPENAI_BASE_URL", "https://api.openai.com/v1");
const MODEL = env("OPENAI_MODEL", "gpt-4o-mini");
const TRANSCRIBE_MODEL = env("OPENAI_TRANSCRIBE_MODEL", "gpt-4o-mini-transcribe");
/** ~1.5 MB of audio as base64: a 2-minute recording at the app's bitrate is about a third of that. */
const AUDIO_MAX_B64 = 2_000_000;
/** How far back a spoken date ("el lunes", "three days ago") may go. */
const MAX_DAYS_BACK = 14;

const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });

const roots = [Buffer.from(APPLE_ROOT_CA_G3, "base64")];
const verifiers: Partial<Record<Environment, SignedDataVerifier>> = {};
function verifier(e: Environment): SignedDataVerifier | undefined {
  if (e === Environment.PRODUCTION && !APP_APPLE_ID) return undefined;
  if (e === Environment.XCODE && !ALLOW_XCODE_PURCHASES) return undefined;
  if (![Environment.PRODUCTION, Environment.SANDBOX, Environment.XCODE].includes(e)) return undefined;
  verifiers[e] ??= new SignedDataVerifier(roots, true, e, BUNDLE_ID, APP_APPLE_ID ? Number(APP_APPLE_ID) : undefined);
  return verifiers[e];
}

/** True when the signed StoreKit 2 transaction is an active Vita Pro subscription for this app. */
async function isPro(jws: unknown): Promise<boolean> {
  if (typeof jws !== "string" || jws.split(".").length !== 3) return false;
  try {
    const claimed = JSON.parse(new TextDecoder().decode(base64urlDecode(jws.split(".")[1]))).environment as Environment;
    const v = verifier(claimed);
    if (!v) return false;
    const tx = await v.verifyAndDecodeTransaction(jws);
    return tx.productId === PRO_PRODUCT_ID && !tx.revocationDate && (tx.expiresDate ?? 0) > Date.now();
  } catch {
    return false;
  }
}

function base64urlDecode(s: string): Uint8Array {
  const b64 = s.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(s.length / 4) * 4, "=");
  return Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
}

const MEAL_TYPES = ["breakfast", "lunch", "dinner", "snack"];

function systemPrompt(today: string): string {
  const weekday = new Date(`${today}T12:00:00Z`).toLocaleDateString("en-US", { weekday: "long", timeZone: "UTC" });
  return [
    "You are a nutrition assistant for a calorie and macro tracker. The user describes what they ate, in Spanish or",
    "English (sometimes mixed), often several meals at once and sometimes on previous days. The text may be a voice",
    "transcript, so ignore filler words and self-corrections (keep the corrected version).",
    `Today is ${weekday} ${today}.`,
    "Split it into one entry per meal eaten (e.g. breakfast and lunch yesterday, dinner today = 3 entries).",
    "For each meal:",
    '- type: "breakfast", "lunch", "dinner" or "snack". Spanish: desayuno = breakfast, comida/almuerzo = lunch,',
    "  cena = dinner, merienda/picoteo = snack. If not said, infer it from the food and context, else null.",
    `- date: the day it was eaten as YYYY-MM-DD, resolved against today (ayer = yesterday, anteayer = 2 days ago,`,
    `  "el lunes" = the most recent Monday). null if the user didn't say a day (it then means the day being logged).`,
    "- dish: what they said they ate for that meal, in their words and language, tidied up.",
    "- title: a short meal name in the user's language.",
    "- items: each food with a realistic portion (use any quantity they gave; otherwise a typical adult portion,",
    "  Spanish portions for Spanish dishes). calories in kcal; protein, carbs, fat in grams. Count cooking oil",
    "  and sauces where the dish usually has them, and drinks with calories (beer, wine, juice, milk in coffee).",
    "- health_score: integer 1-10.",
    "If there is no food at all, return an empty meals list.",
  ].join("\n");
}

const nullable = (t: string) => ({ type: [t, "null"] });
const MEALS_SCHEMA = {
  name: "meals",
  strict: true,
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["meals"],
    properties: {
      meals: {
        type: "array",
        items: {
          type: "object",
          additionalProperties: false,
          required: ["type", "date", "dish", "title", "health_score", "items"],
          properties: {
            type: { type: ["string", "null"], enum: [...MEAL_TYPES, null] },
            date: nullable("string"),
            dish: { type: "string" },
            title: { type: "string" },
            health_score: { type: "integer" },
            items: {
              type: "array",
              items: {
                type: "object",
                additionalProperties: false,
                required: ["name", "calories", "protein", "carbs", "fat"],
                properties: {
                  name: { type: "string" },
                  calories: { type: "number" },
                  protein: { type: "number" },
                  carbs: { type: "number" },
                  fat: { type: "number" },
                },
              },
            },
          },
        },
      },
    },
  },
};

const DAY = /^\d{4}-\d{2}-\d{2}$/;
const addDays = (day: string, n: number) =>
  new Date(Date.parse(`${day}T00:00:00Z`) + n * 86_400_000).toISOString().slice(0, 10);

/** Meals described in `text`; [] when there is no food in it. */
/** An OpenAI error worth telling the user about when it's their own key. */
class KeyError extends Error {
  constructor(readonly code: "invalid_key" | "key_quota") {
    super(code);
  }
}

/** Throws KeyError for an own key that OpenAI refuses (401/403) or that has no credit left (429 insufficient_quota). */
async function check(res: Response, what: string, own: boolean): Promise<void> {
  if (res.ok) return;
  if (own && (res.status === 401 || res.status === 403)) throw new KeyError("invalid_key");
  if (own && res.status === 429) {
    const code = await res.json().then((j) => j?.error?.code, () => undefined);
    if (code === "insufficient_quota") throw new KeyError("key_quota");
  }
  throw new Error(`openai ${what} ${res.status}`);
}

async function analyze(text: string, today: string, key: string, own: boolean): Promise<Record<string, unknown>[]> {
  const res = await fetch(`${OPENAI_BASE_URL}/chat/completions`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      response_format: { type: "json_schema", json_schema: MEALS_SCHEMA },
      temperature: 0.2,
      max_tokens: 2000,
      messages: [{ role: "system", content: systemPrompt(today) }, { role: "user", content: text }],
    }),
    signal: AbortSignal.timeout(25_000),
  });
  await check(res, "chat", own);
  const parsed = JSON.parse((await res.json()).choices?.[0]?.message?.content);
  if (!Array.isArray(parsed?.meals)) throw new Error("bad ai payload");
  const oldest = addDays(today, -MAX_DAYS_BACK);
  return parsed.meals
    .filter((m: any) => Array.isArray(m?.items) && m.items.length > 0 && typeof m?.title === "string")
    .slice(0, 8)
    .map((m: any) => ({
      ...m,
      type: MEAL_TYPES.includes(m.type) ? m.type : null,
      // Never in the future, never further back than two weeks.
      date: typeof m.date === "string" && DAY.test(m.date) && m.date <= today && m.date >= oldest ? m.date : null,
    }));
}

/** Speech to text with OpenAI; the audio is not kept. Spanish and English are detected automatically. */
async function transcribe(audioB64: string, key: string, own: boolean): Promise<string> {
  const bytes = Uint8Array.from(atob(audioB64), (c) => c.charCodeAt(0));
  const form = new FormData();
  form.append("file", new Blob([bytes], { type: "audio/mp4" }), "meal.m4a");
  form.append("model", TRANSCRIBE_MODEL);
  form.append("response_format", "json");
  form.append(
    "prompt",
    "Someone lists what they ate, in Spanish or English: dishes, quantities, desayuno, comida, cena, merienda, " +
      "breakfast, lunch, dinner, ayer, yesterday.",
  );
  const res = await fetch(`${OPENAI_BASE_URL}/audio/transcriptions`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${key}` },
    body: form,
    signal: AbortSignal.timeout(30_000),
  });
  await check(res, "transcribe", own);
  return String((await res.json()).text ?? "").trim();
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

/** OpenAI secret keys: "sk-" then letters, digits, "-" and "_". */
const OPENAI_KEY = /^sk-[A-Za-z0-9_-]{20,300}$/;

/** True when OpenAI accepts the key (a cheap authenticated call that costs nothing). */
async function keyWorks(key: string): Promise<boolean> {
  const res = await fetch(`${OPENAI_BASE_URL}/models/${MODEL}`, {
    headers: { "Authorization": `Bearer ${key}` },
    signal: AbortSignal.timeout(10_000),
  });
  return res.ok;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  let body: {
    action?: string;
    purpose?: string;
    device_id?: string;
    text?: string;
    audio?: string;
    today?: string;
    transaction?: string;
    openai_key?: string;
  };
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const device = body.device_id ?? "";
  if (!UUID.test(device)) return json({ error: "bad_device" }, 400);
  // The user's own OpenAI key, if they set one. Never stored, never logged.
  const ownKey = typeof body.openai_key === "string" ? body.openai_key.trim() : "";
  if (ownKey && !OPENAI_KEY.test(ownKey)) return json({ error: "invalid_key" }, 401);

  // "Save key" in the app: does OpenAI accept it?
  if (body.action === "check_key") {
    if (!ownKey) return json({ error: "invalid_key" }, 401);
    try {
      return (await keyWorks(ownKey)) ? json({ ok: true }) : json({ error: "invalid_key" }, 401);
    } catch {
      return json({ error: "ai_unavailable" }, 502);
    }
  }

  const pro = !ownKey && await isPro(body.transaction);

  // free_remaining: 0 keeps older app versions (which had a free allowance) showing the paywall.
  if (body.action === "status") return json({ pro, free_remaining: 0 });

  const dish = body.purpose === "dish";
  // AI meal logging needs the subscription or your own key: otherwise no OpenAI call. Dish estimates are free.
  if (!pro && !ownKey && !dish) return json({ error: "pro_required", pro: false, free_remaining: 0 }, 402);

  const audio = !dish && typeof body.audio === "string" ? body.audio : "";
  if (audio.length > AUDIO_MAX_B64) return json({ error: "audio_too_long" }, 413);
  const text = (body.text ?? "").trim();
  if (!audio && (!text || text.length > (dish ? DISH_MAX_CHARS : 1000))) return json({ error: "bad_text" }, 400);
  // The user's local date, so "yesterday" means their yesterday. Allow ±1 day around the server's UTC date.
  const utc = new Date().toISOString().slice(0, 10);
  const today = typeof body.today === "string" && DAY.test(body.today) && body.today >= addDays(utc, -1) &&
      body.today <= addDays(utc, 1)
    ? body.today
    : utc;

  // Daily counter: Pro meal logs, or free dish estimates (a device without Pro never uses it for anything else).
  // Own-key requests aren't counted: they don't cost Vita anything.
  if (!ownKey) {
    const { data: remaining, error } = await db.rpc("consume_log", {
      p_device: device, p_pro: true, p_free_limit: 0, p_pro_daily: pro ? PRO_DAILY_LOGS : FREE_DISH_DAILY,
    });
    if (error) return json({ error: "server" }, 500);
    if (remaining < 0) return json({ error: "daily_limit", pro }, 402);
  }
  const refund = () => ownKey ? undefined : db.rpc("refund_log", { p_device: device, p_pro: true });
  const key = ownKey || env("OPENAI_API_KEY");
  const own = !!ownKey;

  try {
    const said = audio ? await transcribe(audio, key, own) : text;
    const meals = said ? (await analyze(said, today, key, own)).slice(0, dish ? 1 : undefined) : [];
    if (meals.length === 0) {
      await refund();
      // Older app versions only understand bad_text here.
      return json({ error: audio ? "no_food" : "bad_text", transcript: said }, 422);
    }
    // `analysis` (first meal) keeps older app versions working.
    return json({ analysis: meals[0], meals, transcript: said, pro, free_remaining: null });
  } catch (e) {
    if (e instanceof KeyError) return json({ error: e.code }, e.code === "invalid_key" ? 401 : 402);
    // Only our own message: never the request, which may hold the user's key.
    console.error(e instanceof Error ? e.message : "error");
    await refund();
    return json({ error: "ai_unavailable" }, 502);
  }
});
