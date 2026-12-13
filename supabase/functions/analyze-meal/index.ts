// Hosted food AI: keeps the OpenAI key off devices, gives each device a free allowance,
// and gives Vita Pro subscribers (verified StoreKit 2 transaction) a daily fair-use cap.
import { createClient } from "npm:@supabase/supabase-js@2";
import { Environment, SignedDataVerifier } from "npm:@apple/app-store-server-library@1.6.0";
import { Buffer } from "node:buffer";
import { APPLE_ROOT_CA_G3 } from "./apple_root.ts";

const env = (k: string, d = "") => Deno.env.get(k) ?? d;
const FREE_LOGS = Number(env("FREE_LOGS", "50"));
const PRO_DAILY_LOGS = Number(env("PRO_DAILY_LOGS", "60"));
const PRO_PRODUCT_ID = env("PRO_PRODUCT_ID", "com.lucaspons.vita.pro.monthly");
const BUNDLE_ID = env("APP_BUNDLE_ID", "com.lucaspons.vita");
const APP_APPLE_ID = env("APP_APPLE_ID");
const ALLOW_XCODE_PURCHASES = env("ALLOW_XCODE_PURCHASES") === "true";
const OPENAI_BASE_URL = env("OPENAI_BASE_URL", "https://api.openai.com/v1");
const MODEL = env("OPENAI_MODEL", "gpt-4o-mini");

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

const SYSTEM_PROMPT =
  "You are a nutrition assistant. The user describes what they ate, in any language, possibly several meals at once " +
  "(e.g. lunch and dinner). Split it into one entry per meal and estimate realistic portions. Return ONLY JSON: " +
  '{"meals": [{"type": "breakfast"|"lunch"|"dinner"|"snack"|null (null if the user did not say which meal), ' +
  '"dish": what they said they ate for that meal, in their words and language, tidied up, ' +
  '"title": short meal name in the user\'s language, "health_score": integer 1-10, ' +
  '"items": [{"name": string, "calories": number, "protein": grams, "carbs": grams, "fat": grams}]}]}.';

const MEAL_TYPES = ["breakfast", "lunch", "dinner", "snack"];

async function chat(system: string, text: string, maxTokens: number): Promise<string> {
  const res = await fetch(`${OPENAI_BASE_URL}/chat/completions`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${env("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      response_format: { type: "json_object" },
      temperature: 0.2,
      max_tokens: maxTokens,
      messages: [{ role: "system", content: system }, { role: "user", content: text }],
    }),
    signal: AbortSignal.timeout(30_000),
  });
  if (!res.ok) throw new Error(`openai ${res.status}`);
  return (await res.json()).choices?.[0]?.message?.content;
}

async function analyze(text: string): Promise<Record<string, unknown>[]> {
  const content = await chat(SYSTEM_PROMPT, text, 1200);
  const parsed = JSON.parse(content);
  const meals = (Array.isArray(parsed?.meals) ? parsed.meals : [parsed])
    .filter((m: any) => Array.isArray(m?.items) && m.items.length > 0 && typeof m?.title === "string")
    .slice(0, 4)
    .map((m: any) => ({ ...m, type: MEAL_TYPES.includes(m.type) ? m.type : null }));
  if (meals.length === 0) throw new Error("bad ai payload");
  return meals;
}

const DISHES_PROMPT =
  "You are a nutrition assistant helping someone list the dishes they eat often, so they can log them later in one tap. " +
  "They describe their usual dishes, in any language, often grouped by meal (\"for breakfast I have oatmeal or toast with egg; " +
  "lunch is usually chicken and rice\"). Split the text into separate dishes: each alternative (\"or\", \"sometimes\", a new " +
  "sentence) is its own dish, while things eaten together (\"toast with egg and coffee\") are one dish. Do not invent dishes. " +
  "Estimate one typical portion of each. Return ONLY JSON: " +
  '{"dishes": [{"name": dish name in the user\'s language, at most 40 characters, ' +
  '"short_name": at most 18 characters, for a small widget button, ' +
  '"meals": array of one or more of "breakfast","lunch","dinner","snack" (the meals the user said; ' +
  'if none was said, the most likely one; several if they said so, e.g. \"for lunch or dinner\"), ' +
  '"health_score": integer 1-10, "calories": number, "protein": grams, "carbs": grams, "fat": grams}]}.';

const MAX_DISHES = 25;

async function analyzeDishes(text: string): Promise<Record<string, unknown>[]> {
  const content = await chat(DISHES_PROMPT, text, 3000);
  const parsed = JSON.parse(content);
  const dishes = (Array.isArray(parsed?.dishes) ? parsed.dishes : [])
    .filter((d: any) => typeof d?.name === "string" && d.name.trim() && Number(d?.calories) > 0)
    .slice(0, MAX_DISHES)
    .map((d: any) => {
      const meals = (Array.isArray(d.meals) ? d.meals : [d.meals]).filter((m: unknown) => MEAL_TYPES.includes(m as string));
      return {
        name: String(d.name).trim().slice(0, 40),
        short_name: typeof d.short_name === "string" ? d.short_name.trim().slice(0, 18) : null,
        meals: meals.length ? [...new Set(meals)] : ["lunch"],
        health_score: Number(d.health_score) || 6,
        calories: Number(d.calories) || 0,
        protein: Number(d.protein) || 0,
        carbs: Number(d.carbs) || 0,
        fat: Number(d.fat) || 0,
      };
    });
  if (dishes.length === 0) throw new Error("bad ai payload");
  return dishes;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  let body: { action?: string; device_id?: string; text?: string; transaction?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const device = body.device_id ?? "";
  if (!UUID.test(device)) return json({ error: "bad_device" }, 400);
  const pro = await isPro(body.transaction);

  if (body.action === "status") {
    const { data, error } = await db.rpc("free_remaining", { p_device: device, p_free_limit: FREE_LOGS });
    if (error) return json({ error: "server" }, 500);
    return json({ pro, free_remaining: data });
  }

  const text = (body.text ?? "").trim();
  // A list of usual dishes runs longer than one meal; it still costs a single log.
  const forDishes = body.action === "dishes";
  if (!text || text.length > (forDishes ? 3000 : 1000)) return json({ error: "bad_text" }, 400);

  const { data: remaining, error } = await db.rpc("consume_log", {
    p_device: device, p_pro: pro, p_free_limit: FREE_LOGS, p_pro_daily: PRO_DAILY_LOGS,
  });
  if (error) return json({ error: "server" }, 500);
  if (remaining < 0) return json({ error: pro ? "daily_limit" : "free_limit", pro, free_remaining: 0 }, 402);

  try {
    if (forDishes) {
      const dishes = await analyzeDishes(text);
      return json({ dishes, pro, free_remaining: pro ? null : remaining });
    }
    const meals = await analyze(text);
    // `analysis` (first meal) keeps older app versions working.
    return json({ analysis: meals[0], meals, pro, free_remaining: pro ? null : remaining });
  } catch (e) {
    console.error(e);
    await db.rpc("refund_log", { p_device: device, p_pro: pro });
    return json({ error: "ai_unavailable" }, 502);
  }
});
