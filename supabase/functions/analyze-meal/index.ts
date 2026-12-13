// Hosted food AI: keeps the OpenAI key off devices. Logging meals (voice or text) is for Vita Pro subscribers
// (verified StoreKit 2 transaction), with a daily fair-use cap; everyone else gets 402 pro_required.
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

async function analyze(text: string): Promise<Record<string, unknown>[]> {
  const res = await fetch(`${OPENAI_BASE_URL}/chat/completions`, {
    method: "POST",
    headers: { "Authorization": `Bearer ${env("OPENAI_API_KEY")}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      response_format: { type: "json_object" },
      temperature: 0.2,
      max_tokens: 1200,
      messages: [{ role: "system", content: SYSTEM_PROMPT }, { role: "user", content: text }],
    }),
    signal: AbortSignal.timeout(20_000),
  });
  if (!res.ok) throw new Error(`openai ${res.status}`);
  const content = (await res.json()).choices?.[0]?.message?.content;
  const parsed = JSON.parse(content);
  const meals = (Array.isArray(parsed?.meals) ? parsed.meals : [parsed])
    .filter((m: any) => Array.isArray(m?.items) && m.items.length > 0 && typeof m?.title === "string")
    .slice(0, 4)
    .map((m: any) => ({ ...m, type: MEAL_TYPES.includes(m.type) ? m.type : null }));
  if (meals.length === 0) throw new Error("bad ai payload");
  return meals;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  let body: { action?: string; purpose?: string; device_id?: string; text?: string; transaction?: string };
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

  const dish = body.purpose === "dish";
  // AI meal logging is a Vita Pro feature: no verified subscription, no OpenAI call. Dish estimates are free.
  if (!pro && !dish) return json({ error: "pro_required", pro: false, free_remaining: 0 }, 402);

  const text = (body.text ?? "").trim();
  if (!text || text.length > (dish ? DISH_MAX_CHARS : 1000)) return json({ error: "bad_text" }, 400);

  // Daily counter: Pro meal logs, or free dish estimates (a device without Pro never uses it for anything else).
  const { data: remaining, error } = await db.rpc("consume_log", {
    p_device: device, p_pro: true, p_free_limit: 0, p_pro_daily: pro ? PRO_DAILY_LOGS : FREE_DISH_DAILY,
  });
  if (error) return json({ error: "server" }, 500);
  if (remaining < 0) return json({ error: "daily_limit", pro }, 402);

  try {
    const meals = (await analyze(text)).slice(0, dish ? 1 : undefined);
    // `analysis` (first meal) keeps older app versions working.
    return json({ analysis: meals[0], meals, pro, free_remaining: null });
  } catch (e) {
    console.error(e);
    await db.rpc("refund_log", { p_device: device, p_pro: true });
    return json({ error: "ai_unavailable" }, 502);
  }
});
