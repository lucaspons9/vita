// Hosted food AI: keeps the OpenAI key off devices. Logging meals (voice or text) is for Vita Pro subscribers.
// Voice: the app uploads the recorded audio (base64 m4a); it's transcribed with OpenAI and never stored.
// (verified StoreKit 2 transaction), with a daily fair-use cap; everyone else gets 402 pro_required.
// Estimating one saved dish ("purpose": "dish", a short name) is free for everyone, FREE_DISH_DAILY a day.
// Onboarding "What do you usually eat?" ("purpose": "dishes", a recording) is free too: up to ONBOARDING_RUNS
// onboardings per device, ONBOARDING_RECORDINGS recordings each, and at most MAX_DISHES dishes back.
// Onboarding "Try it" ("purpose": "try", a recording → meals, like a Pro voice log) is free, on those same caps.
// "Foods you don't eat" ("purpose": "avoid", a recording → short food names) is free, on the daily dish counter.
// The coach ("purpose": "chat", a question about your own data, typed or recorded) is for subscribers, CHAT_DAILY
// questions a day. The data summary and the conversation are passed to OpenAI and not stored or logged.
import { createClient } from "npm:@supabase/supabase-js@2";
import { Environment, SignedDataVerifier } from "npm:@apple/app-store-server-library@1.6.0";
import { Buffer } from "node:buffer";
import { APPLE_ROOT_CA_G3 } from "./apple_root.ts";

const env = (k: string, d = "") => Deno.env.get(k) ?? d;
const PRO_DAILY_LOGS = Number(env("PRO_DAILY_LOGS", "60"));
const CHAT_DAILY = Number(env("CHAT_DAILY", "30"));
const FREE_DISH_DAILY = Number(env("FREE_DISH_DAILY", "30"));
const DISH_MAX_CHARS = 60;
const ONBOARDING_RUNS = Number(env("ONBOARDING_RUNS", "5"));
const ONBOARDING_RECORDINGS = Number(env("ONBOARDING_RECORDINGS", "3"));
/** All devices together, per day: a ceiling on what free onboarding dictation can cost. */
const ONBOARDING_GLOBAL_DAILY = Number(env("ONBOARDING_GLOBAL_DAILY", "2000"));
const MAX_DISHES = 20;
/** About 2 minutes of the app's speech-quality audio. */
const DISHES_AUDIO_MAX_B64 = 1_000_000;
const PRO_PRODUCT_ID = env("PRO_PRODUCT_ID", "com.lucaspons.vita.pro.monthly");
const BUNDLE_ID = env("APP_BUNDLE_ID", "com.lucaspons.vita");
const APP_APPLE_ID = env("APP_APPLE_ID");
const ALLOW_XCODE_PURCHASES = env("ALLOW_XCODE_PURCHASES") === "true";
const OPENAI_BASE_URL = env("OPENAI_BASE_URL", "https://api.openai.com/v1");
const MODEL = env("OPENAI_MODEL", "gpt-4o-mini");
// For the takeaways on Stats. Keep in step with OpenAIDirect.swift.
const TAKEAWAYS_MODEL = env("OPENAI_TAKEAWAYS_MODEL", "gpt-4o");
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
    "- standard: the same meal as a fixed list of its main components, ALWAYS in English, lowercase, singular, plain",
    "  food names with no cooking methods, brands, sizes or adjectives, most important first, comma-separated",
    '  (e.g. "chicken, rice, salad"). The same food must always get exactly the same standard, whatever the wording.',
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
          required: ["type", "date", "dish", "title", "standard", "health_score", "items"],
          properties: {
            type: { type: ["string", "null"], enum: [...MEAL_TYPES, null] },
            date: nullable("string"),
            dish: { type: "string" },
            title: { type: "string" },
            standard: { type: "string" },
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
async function analyze(text: string, today: string): Promise<Record<string, unknown>[]> {
  const res = await fetch(`${OPENAI_BASE_URL}/chat/completions`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${env("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      response_format: { type: "json_schema", json_schema: MEALS_SCHEMA },
      temperature: 0.2,
      max_tokens: 2000,
      messages: [{ role: "system", content: systemPrompt(today) }, { role: "user", content: text }],
    }),
    signal: AbortSignal.timeout(25_000),
  });
  if (!res.ok) throw new Error(`openai ${res.status}`);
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

const DISHES_PROMPT = [
  "You help set up a calorie and macro tracker. The user lists the dishes they usually eat, in Spanish or English",
  "(sometimes mixed). The text is a voice transcript: ignore filler words and keep self-corrections.",
  `Return the distinct dishes, at most ${MAX_DISHES} in total, the ones they mention most clearly first.`,
  "- A dish with alternatives becomes one dish per combination: \"chicken with rice or salad\" is",
  "  \"Chicken with rice\" and \"Chicken with salad\"; \"eggs or yogurt with fruit\" is \"Eggs with fruit\" and",
  "  \"Yogurt with fruit\". Never return more than the limit, combinations included.",
  "- name: short, in the user's words and language, sentence case: only the first letter capitalised, e.g.",
  "  \"Chicken with rice\", \"Tortilla de patatas\" (max 40 characters).",
  '- meals: when they eat it, any of "breakfast", "lunch", "dinner", "snack". Spanish: desayuno = breakfast,',
  "  comida/almuerzo = lunch, cena = dinner, merienda = snack. Use only what they said. If they didn't say and it's a",
  '  main dish, return ["lunch", "dinner"]; if it is clearly breakfast food or a snack, return that one.',
  "- calories (kcal), protein, carbs, fat (grams) for one typical adult portion (Spanish portions for Spanish dishes),",
  "  counting cooking oil and sauces the dish usually has.",
  "- health_score: integer 1-10.",
  "Skip drinks with no calories and anything that isn't food. If there is no food at all, return an empty list.",
].join("\n");

const DISHES_SCHEMA = {
  name: "dishes",
  strict: true,
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["dishes"],
    properties: {
      dishes: {
        type: "array",
        items: {
          type: "object",
          additionalProperties: false,
          required: ["name", "meals", "calories", "protein", "carbs", "fat", "health_score"],
          properties: {
            name: { type: "string" },
            meals: { type: "array", items: { type: "string", enum: MEAL_TYPES } },
            calories: { type: "number" },
            protein: { type: "number" },
            carbs: { type: "number" },
            fat: { type: "number" },
            health_score: { type: "integer" },
          },
        },
      },
    },
  },
};

/** The dishes someone usually eats, from what they said: at most MAX_DISHES, combinations counted. */
async function analyzeDishes(text: string): Promise<Record<string, unknown>[]> {
  const res = await fetch(`${OPENAI_BASE_URL}/chat/completions`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${env("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      response_format: { type: "json_schema", json_schema: DISHES_SCHEMA },
      temperature: 0.2,
      max_tokens: 2500,
      messages: [{ role: "system", content: DISHES_PROMPT }, { role: "user", content: text }],
    }),
    signal: AbortSignal.timeout(30_000),
  });
  if (!res.ok) throw new Error(`openai ${res.status}`);
  const parsed = JSON.parse((await res.json()).choices?.[0]?.message?.content);
  if (!Array.isArray(parsed?.dishes)) throw new Error("bad ai payload");
  const seen = new Set<string>();
  const num = (v: unknown) => Math.max(0, Math.round(Number(v) || 0));
  return parsed.dishes
    .filter((d: any) => typeof d?.name === "string" && d.name.trim())
    .map((d: any) => {
      const meals = [...new Set((Array.isArray(d.meals) ? d.meals : []).filter((m: string) => MEAL_TYPES.includes(m)))];
      return {
        name: d.name.trim().slice(0, 40),
        meals: meals.length ? meals : ["lunch", "dinner"],
        calories: num(d.calories),
        protein: num(d.protein),
        carbs: num(d.carbs),
        fat: num(d.fat),
        health_score: Math.min(10, Math.max(1, num(d.health_score) || 7)),
      };
    })
    .filter((d: any) => {
      const key = d.name.toLowerCase();
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    })
    .slice(0, MAX_DISHES);
}

const MEALS_HINT = "Someone lists what they ate, in Spanish or English: dishes, quantities, desayuno, comida, cena, " +
  "merienda, breakfast, lunch, dinner, ayer, yesterday.";
const DISHES_HINT = "Someone lists the dishes they usually eat, in Spanish or English: desayuno, comida, cena, " +
  "breakfast, lunch, dinner, con, with, o, or.";

/** Speech to text with OpenAI; the audio is not kept. Spanish and English are detected automatically. */
async function transcribe(audioB64: string, hint = MEALS_HINT): Promise<string> {
  const bytes = Uint8Array.from(atob(audioB64), (c) => c.charCodeAt(0));
  const form = new FormData();
  form.append("file", new Blob([bytes], { type: "audio/mp4" }), "meal.m4a");
  form.append("model", TRANSCRIBE_MODEL);
  form.append("response_format", "json");
  form.append("prompt", hint);
  const res = await fetch(`${OPENAI_BASE_URL}/audio/transcriptions`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${env("OPENAI_API_KEY")}` },
    body: form,
    signal: AbortSignal.timeout(30_000),
  });
  if (!res.ok) throw new Error(`openai transcribe ${res.status}`);
  return String((await res.json()).text ?? "").trim();
}

/** The user's local date, so "yesterday" means their yesterday. Allows ±1 day around the server's UTC date. */
function localDay(claimed: unknown): string {
  const utc = new Date().toISOString().slice(0, 10);
  return typeof claimed === "string" && DAY.test(claimed) && claimed >= addDays(utc, -1) && claimed <= addDays(utc, 1)
    ? claimed
    : utc;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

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
    session_id?: string;
  };
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const device = body.device_id ?? "";
  if (!UUID.test(device)) return json({ error: "bad_device" }, 400);
  const pro = await isPro(body.transaction);

  // free_remaining: 0 keeps older app versions (which had a free allowance) showing the paywall.
  if (body.action === "status") return json({ pro, free_remaining: 0 });

  if (body.purpose === "dishes") return onboardingDishes(device, body.session_id ?? "", body.audio);
  if (body.purpose === "try") return onboardingTry(device, body.session_id ?? "", body.audio, body.today);
  if (body.purpose === "avoid") return avoidFoods(device, body.audio, pro);
  if (body.purpose === "nextup") return nextUp(device, pro, (body as Record<string, unknown>).nextup);
  if (body.purpose === "chat") return chat(device, pro, (body as Record<string, unknown>).chat);

  const dish = body.purpose === "dish";
  // AI meal logging is a Vita Pro feature: no verified subscription, no OpenAI call. Dish estimates are free.
  if (!pro && !dish) return json({ error: "pro_required", pro: false, free_remaining: 0 }, 402);

  const audio = !dish && typeof body.audio === "string" ? body.audio : "";
  if (audio.length > AUDIO_MAX_B64) return json({ error: "audio_too_long" }, 413);
  const text = (body.text ?? "").trim();
  if (!audio && (!text || text.length > (dish ? DISH_MAX_CHARS : 1000))) return json({ error: "bad_text" }, 400);
  const today = localDay(body.today);

  // Daily counter: Pro meal logs, or free dish estimates (a device without Pro never uses it for anything else).
  const { data: remaining, error } = await db.rpc("consume_log", {
    p_device: device, p_pro: true, p_free_limit: 0, p_pro_daily: pro ? PRO_DAILY_LOGS : FREE_DISH_DAILY,
  });
  if (error) return json({ error: "server" }, 500);
  if (remaining < 0) return json({ error: "daily_limit", pro }, 402);

  try {
    const said = audio ? await transcribe(audio) : text;
    const meals = said ? (await analyze(said, today)).slice(0, dish ? 1 : undefined) : [];
    if (meals.length === 0) {
      await db.rpc("refund_log", { p_device: device, p_pro: true });
      // Older app versions only understand bad_text here.
      return json({ error: audio ? "no_food" : "bad_text", transcript: said }, 422);
    }
    // `analysis` (first meal) keeps older app versions working.
    return json({ analysis: meals[0], meals, transcript: said, pro, free_remaining: null });
  } catch (e) {
    console.error(e);
    await db.rpc("refund_log", { p_device: device, p_pro: true });
    return json({ error: "ai_unavailable" }, 502);
  }
});

/** Onboarding: a recording of the dishes you usually eat → up to MAX_DISHES dishes for My dishes. Free, capped. */
async function onboardingDishes(device: string, session: string, audio: unknown): Promise<Response> {
  if (!UUID.test(session)) return json({ error: "bad_session" }, 400);
  if (typeof audio !== "string" || !audio) return json({ error: "bad_audio" }, 400);
  if (audio.length > DISHES_AUDIO_MAX_B64) return json({ error: "audio_too_long" }, 413);

  const { data: left, error } = await db.rpc("consume_onboarding_dishes", {
    p_device: device,
    p_session: session,
    p_max_runs: ONBOARDING_RUNS,
    p_max_recordings: ONBOARDING_RECORDINGS,
    p_global_daily: ONBOARDING_GLOBAL_DAILY,
  });
  if (error) return json({ error: "server" }, 500);
  if (left === -1) return json({ error: "onboarding_limit" }, 429);
  if (left === -2) return json({ error: "recording_limit" }, 429);
  if (left < 0) return json({ error: "busy" }, 503);

  const refund = () => db.rpc("refund_onboarding_dishes", { p_device: device, p_session: session });
  try {
    const said = await transcribe(audio, DISHES_HINT);
    const dishes = said ? await analyzeDishes(said) : [];
    if (dishes.length === 0) {
      await refund();
      return json({ error: "no_food", transcript: said }, 422);
    }
    return json({ dishes, transcript: said, recordings_left: left });
  } catch (e) {
    console.error(e);
    await refund();
    return json({ error: "ai_unavailable" }, 502);
  }
}

/** Onboarding "Try it": a recording of what you ate → meals. Free, on the onboarding caps. */
async function onboardingTry(device: string, session: string, audio: unknown, day: unknown): Promise<Response> {
  if (!UUID.test(session)) return json({ error: "bad_session" }, 400);
  if (typeof audio !== "string" || !audio) return json({ error: "bad_audio" }, 400);
  if (audio.length > DISHES_AUDIO_MAX_B64) return json({ error: "audio_too_long" }, 413);

  const { data: left, error } = await db.rpc("consume_onboarding_dishes", {
    p_device: device,
    p_session: session,
    p_max_runs: ONBOARDING_RUNS,
    p_max_recordings: ONBOARDING_RECORDINGS,
    p_global_daily: ONBOARDING_GLOBAL_DAILY,
  });
  if (error) return json({ error: "server" }, 500);
  if (left === -1) return json({ error: "onboarding_limit" }, 429);
  if (left === -2) return json({ error: "recording_limit" }, 429);
  if (left < 0) return json({ error: "busy" }, 503);

  const refund = () => db.rpc("refund_onboarding_dishes", { p_device: device, p_session: session });
  try {
    const said = await transcribe(audio);
    const meals = said ? await analyze(said, localDay(day)) : [];
    if (meals.length === 0) {
      await refund();
      return json({ error: "no_food", transcript: said }, 422);
    }
    return json({ meals, transcript: said, recordings_left: left });
  } catch (e) {
    console.error(e);
    await refund();
    return json({ error: "ai_unavailable" }, 502);
  }
}

const MAX_AVOID = 30;
const AVOID_PROMPT = [
  "The user says which foods they don't eat or want to avoid (allergies, intolerances, diets, dislikes), in Spanish or",
  "English. The text is a voice transcript: ignore filler words and keep self-corrections.",
  `Return each food, ingredient, food group or diet as a short name, at most ${MAX_AVOID}, in the user's language,`,
  'sentence case: "Pork", "Mushrooms", "Lactose", "Gluten", "Vegetarian", "Spicy food", "Cerdo", "Marisco".',
  "One item per thing said; no duplicates, no explanations. If nothing like that is said, return an empty list.",
].join("\n");
const AVOID_SCHEMA = {
  name: "avoid",
  strict: true,
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["foods"],
    properties: { foods: { type: "array", items: { type: "string" } } },
  },
};
const AVOID_HINT = "Someone says which foods they don't eat, in Spanish or English: no como, alergia, intolerante, " +
  "vegetariano, I don't eat, allergic, vegetarian, pork, gluten, lactose.";

/** "Foods you don't eat": a recording → short food names. Free, on the same daily counter as dish estimates. */
async function avoidFoods(device: string, audio: unknown, pro: boolean): Promise<Response> {
  if (typeof audio !== "string" || !audio) return json({ error: "bad_audio" }, 400);
  if (audio.length > DISHES_AUDIO_MAX_B64) return json({ error: "audio_too_long" }, 413);
  const { data: remaining, error } = await db.rpc("consume_log", {
    p_device: device, p_pro: true, p_free_limit: 0, p_pro_daily: pro ? PRO_DAILY_LOGS : FREE_DISH_DAILY,
  });
  if (error) return json({ error: "server" }, 500);
  if (remaining < 0) return json({ error: "daily_limit" }, 429);
  const refund = () => db.rpc("refund_log", { p_device: device, p_pro: true });
  try {
    const said = await transcribe(audio, AVOID_HINT);
    let foods: string[] = [];
    if (said) {
      const res = await fetch(`${OPENAI_BASE_URL}/chat/completions`, {
        method: "POST",
        headers: { "Authorization": `Bearer ${env("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          model: MODEL,
          response_format: { type: "json_schema", json_schema: AVOID_SCHEMA },
          temperature: 0,
          max_tokens: 600,
          messages: [{ role: "system", content: AVOID_PROMPT }, { role: "user", content: said }],
        }),
        signal: AbortSignal.timeout(25_000),
      });
      if (!res.ok) throw new Error(`openai ${res.status}`);
      const parsed = JSON.parse((await res.json()).choices?.[0]?.message?.content);
      const seen = new Set<string>();
      foods = (Array.isArray(parsed?.foods) ? parsed.foods : [])
        .filter((f: unknown): f is string => typeof f === "string" && f.trim().length > 0)
        .map((f: string) => f.trim().slice(0, 40))
        .filter((f: string) => !seen.has(f.toLowerCase()) && !!seen.add(f.toLowerCase()))
        .slice(0, MAX_AVOID);
    }
    if (foods.length === 0) {
      await refund();
      return json({ error: "no_food", transcript: said }, 422);
    }
    return json({ foods, transcript: said });
  } catch (e) {
    console.error(e);
    await refund();
    return json({ error: "ai_unavailable" }, 502);
  }
}

// MARK: Home's "Next up" ("purpose": "nextup"): one dish idea for the next meal, for subscribers, counted like a log.

const NEXTUP_PROMPT = [
  "You suggest what to eat next in a calorie and macro tracker. You get JSON: meal (breakfast, lunch, dinner or",
  "snack), kcal and protein (grams) to aim for at that meal, eaten (what the user ate today), dishes (their usual",
  "dishes: name, meals, kcal, protein), avoid (foods they don't eat, in their words; may be empty) and exclude",
  "(ideas already shown).",
  "Suggest ONE dish for that meal:",
  "- Close to the kcal target, with at least the protein target when you can.",
  "- Either one of their dishes that suits the meal (use its exact name, kcal and protein), or a new dish close to",
  "  their taste: similar cuisine and ingredients. Vary from what they already ate today.",
  "- Never anything that goes against avoid (diets, allergies, intolerances, foods they dislike). Never a name in exclude.",
  "- name: short (max 40 characters), sentence case, in the language of their dish names (English if there are none).",
  "- kcal and protein (grams) for the portion you suggest.",
  "- reason: one short sentence (max 70 characters) in the same language, on why it fits now.",
  "- from_my_dishes: true only when it is one of their dishes.",
].join("\n");

const NEXTUP_SCHEMA = {
  name: "nextup",
  strict: true,
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["name", "kcal", "protein", "reason", "from_my_dishes"],
    properties: {
      name: { type: "string" },
      kcal: { type: "number" },
      protein: { type: "number" },
      reason: { type: "string" },
      from_my_dishes: { type: "boolean" },
    },
  },
};

type NextUpInput = {
  meal: string;
  kcal: number;
  protein: number;
  eaten: { title: string; kcal: number }[];
  dishes: { name: string; meals: string[]; kcal: number; protein: number }[];
  avoid: string;
  exclude: string[];
};

const clampInt = (v: unknown, max: number) => Math.min(max, Math.max(0, Math.round(Number(v) || 0)));
const str = (v: unknown, max: number) => (typeof v === "string" ? v.trim().slice(0, max) : "");

/** The app's request, rebuilt from known fields only and trimmed to size; null when unusable. */
function nextUpInput(raw: unknown): NextUpInput | null {
  const r = raw as Record<string, unknown> | null;
  if (!r || typeof r !== "object" || !MEAL_TYPES.includes(r.meal as string)) return null;
  const list = (v: unknown, n: number) => (Array.isArray(v) ? v.slice(0, n) : []);
  return {
    meal: r.meal as string,
    kcal: clampInt(r.kcal, 3000),
    protein: clampInt(r.protein, 300),
    eaten: list(r.eaten, 12).map((e: any) => ({ title: str(e?.title, 60), kcal: clampInt(e?.kcal, 5000) }))
      .filter((e) => e.title),
    dishes: list(r.dishes, MAX_DISHES).map((d: any) => ({
      name: str(d?.name, 40),
      meals: list(d?.meals, 4).filter((m: unknown) => MEAL_TYPES.includes(m as string)) as string[],
      kcal: clampInt(d?.kcal, 5000),
      protein: clampInt(d?.protein, 300),
    })).filter((d) => d.name),
    avoid: str(r.avoid, 300),
    exclude: list(r.exclude, 5).map((x: unknown) => str(x, 60)).filter(Boolean),
  };
}

/** One dish idea for the next meal, clamped; null when the answer is unusable or already shown. */
async function suggestNext(input: NextUpInput): Promise<Record<string, unknown> | null> {
  const res = await fetch(`${OPENAI_BASE_URL}/chat/completions`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${env("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      response_format: { type: "json_schema", json_schema: NEXTUP_SCHEMA },
      temperature: 0.8,
      max_tokens: 300,
      messages: [{ role: "system", content: NEXTUP_PROMPT }, { role: "user", content: JSON.stringify(input) }],
    }),
    signal: AbortSignal.timeout(20_000),
  });
  if (!res.ok) throw new Error(`openai ${res.status}`);
  const p = JSON.parse((await res.json()).choices?.[0]?.message?.content);
  const name = str(p?.name, 60);
  const lower = name.toLowerCase();
  if (!name || input.exclude.some((x) => x.toLowerCase() === lower)) return null;
  return {
    name,
    kcal: clampInt(p.kcal, 3000),
    protein: clampInt(p.protein, 300),
    reason: str(p.reason, 90),
    from_my_dishes: input.dishes.some((d) => d.name.toLowerCase() === lower),
  };
}

/** Home's "Next up": one dish idea for the next meal. Subscribers only; counts against the daily cap like a log. */
async function nextUp(device: string, pro: boolean, raw: unknown): Promise<Response> {
  if (!pro) return json({ error: "pro_required", pro: false, free_remaining: 0 }, 402);
  const input = nextUpInput(raw);
  if (!input) return json({ error: "bad_request" }, 400);

  const { data: remaining, error } = await db.rpc("consume_log", {
    p_device: device, p_pro: true, p_free_limit: 0, p_pro_daily: PRO_DAILY_LOGS,
  });
  if (error) return json({ error: "server" }, 500);
  if (remaining < 0) return json({ error: "daily_limit", pro }, 402);

  try {
    const idea = await suggestNext(input);
    if (!idea) {
      await db.rpc("refund_log", { p_device: device, p_pro: true });
      return json({ error: "ai_unavailable" }, 502);
    }
    return json({ nextup: idea, pro });
  } catch (e) {
    console.error(e);
    await db.rpc("refund_log", { p_device: device, p_pro: true });
    return json({ error: "ai_unavailable" }, 502);
  }
}

// MARK: The coach ("purpose": "chat"): questions about your own data. Keep the prompt and limits in step with the app.

const CHAT_MAX_TURNS = 10;
const CHAT_MAX_CHARS = 1000;
const CHAT_MAX_CONTEXT = 8000;
const CHAT_PROMPT = [
  "You are the coach in Vita, a health app. You get a summary of the user's own data and their questions.",
  "- Answer from that data. When it isn't enough to say, say so. Never invent numbers.",
  "- Be short and plain: at most about 100 words, no headings or markdown. Add one concrete next step when useful.",
  "- You are not a doctor: no diagnosis or treatment. For symptoms or worrying readings, tell them to see a doctor.",
  "- Calories burned and the scores are estimates. Recovery already includes sleep, so don't present their link as a finding.",
  "- Never suggest foods they don't eat, or extreme diets, fasting or training through pain.",
  "- Reply in the language of the question.",
].join("\n");
const CHAT_HINT = "Someone asks a health coach about their sleep, activity, food or heart rate, in Spanish or English.";

type Turn = { role: "user" | "assistant"; content: string };

/** A question to the coach, typed or recorded. Subscribers only, with its own daily cap. */
async function chat(device: string, pro: boolean, raw: unknown): Promise<Response> {
  if (!pro) return json({ error: "pro_required", pro: false, free_remaining: 0 }, 402);
  const r = raw as Record<string, unknown> | null;
  if (!r || typeof r !== "object") return json({ error: "bad_request" }, 400);
  const audio = typeof r.audio === "string" ? r.audio : "";
  if (audio.length > AUDIO_MAX_B64) return json({ error: "audio_too_long" }, 413);
  const context = str(r.context, CHAT_MAX_CONTEXT);
  const messages: Turn[] = (Array.isArray(r.messages) ? r.messages.slice(-CHAT_MAX_TURNS) : [])
    .map((m: any): Turn => ({ role: m?.role === "assistant" ? "assistant" : "user", content: str(m?.content, CHAT_MAX_CHARS) }))
    .filter((m) => m.content);
  // A recording is the new question; otherwise the last message is.
  if (!audio && messages.at(-1)?.role !== "user") return json({ error: "bad_request" }, 400);

  const { data: remaining, error } = await db.rpc("consume_chat", { p_device: device, p_daily: CHAT_DAILY });
  if (error) return json({ error: "server" }, 500);
  if (remaining < 0) return json({ error: "daily_limit", pro }, 402);
  const refund = () => db.rpc("refund_chat", { p_device: device });

  try {
    let transcript: string | null = null;
    if (audio) {
      transcript = await transcribe(audio, CHAT_HINT);
      if (!transcript) {
        await refund();
        return json({ error: "no_speech" }, 422);
      }
      messages.push({ role: "user", content: transcript.slice(0, CHAT_MAX_CHARS) });
    }
    const res = await fetch(`${OPENAI_BASE_URL}/chat/completions`, {
      method: "POST",
      headers: { "Authorization": `Bearer ${env("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        model: r.deep === true ? TAKEAWAYS_MODEL : MODEL,
        temperature: 0.4,
        max_tokens: 400,
        messages: [{ role: "system", content: `${CHAT_PROMPT}\n\nTheir data:\n${context}` }, ...messages],
      }),
      signal: AbortSignal.timeout(30_000),
    });
    if (!res.ok) throw new Error(`openai ${res.status}`);
    const reply = String((await res.json()).choices?.[0]?.message?.content ?? "").trim();
    if (!reply) throw new Error("empty reply");
    return json({ reply, transcript, pro });
  } catch (e) {
    console.error(e);
    await refund();
    return json({ error: "ai_unavailable" }, 502);
  }
}
