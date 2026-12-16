# Vita

A minimalist, proactive health companion for iOS: tell it what you ate by voice, it reads your walking distance and sleep from Apple Health, and it tells you what to do next (what to eat before each meal, when to move, when to go to bed). A "busy period" mode shifts the focus to sleep.

## Features
- One-question-per-screen onboarding (sex, age, height, weight, goal, pace, workouts, daily schedule, focus, "What do you usually eat?") → personal plan (kcal + macros, daily km walked, sleep window)
- **"What do you usually eat?"** (onboarding, free, voice only, skippable): say the dishes you eat often; the server transcribes it and returns at most 20 dish cards (alternatives become one card each: "chicken with rice or salad" → two), each for the meal you said or, when you didn't, lunch and dinner. Kept cards go to My dishes (a dish can be for two meals). The same screen opens from You → My dishes → "Dictate your dishes", counted the same way (each opening is one run). Under it, **Foods you don't eat**: dictate allergies, diets or dislikes and they come back as small name-only cards (server `"purpose": "avoid"`, free on the daily dish counter); Next up never suggests them. The server allows 5 onboardings per iPhone, 3 recordings each, and a global daily ceiling (`ONBOARDING_RUNS`, `ONBOARDING_RECORDINGS`, `ONBOARDING_GLOBAL_DAILY`; table `onboarding_dish_runs`).
- **Today** (one screen, no scrolling on a regular iPhone): date and "Today" with Busy week and the day's full list; a week strip to pick a day, three dots under each (sleep, walking, food: bright when met, faint when missed); "This week" workout minutes and sleep average; the food card (calorie ring, protein / carbs / fat, "Dictate what you ate", which logs to the day shown, today or a past one, and My dishes); sleep (−30 / +30) and walking (your two usual activities) tiles; and "Next up" as plain text above the tab bar: mostly the next meal, picked from your own dishes (calories that fit what's left, protein you still need, a different one each day) with "Log it" and "Dictate lunch"; with AI features, an AI idea from your dishes or close to your taste (never foods you don't eat), with "Another idea"; or more sleep, a workout or a walk when food is on track (on past days, a one-line summary of that day)
- **Voice food logging** with **AI features** (subscription, or your own OpenAI API key) (tap the mic, say everything you ate in English or Spanish, tap stop: the audio is transcribed and split by OpenAI into one card per meal with calories, protein, carbs, fat, the meal and the day, e.g. "ayer cené…" lands on yesterday; no transcript is shown). Without AI features, meals can be typed and are matched against a built-in food list.
- **Vita Score**: one 0–100 number for the day from sleep, activity and food (sleep counts double in a busy period), with a trend vs your week
- **Proactive reminders** that react to what actually happened: meal reminders disappear once that meal is logged or skipped, the walking nudge only fires when you're behind, wind-down comes earlier after a short night. Actions: *Log by voice*, *Skip this meal*, *Remind me later*. Meal times adapt to when you actually log.
- **Background updates**: Apple Health background delivery (walking distance hourly, sleep immediately) and iOS background refresh re-plan reminders and refresh widgets without opening the app
- **Busy period**: earlier bedtime, lower walking goal, no calorie cut
- **Stats**: a "Focus this week" card naming the one thing to work on (sleep, walking and food first, workouts once those are on track), then Sleep (average, nights on goal, sleep debt), Walking (km a day, days on goal, best day), Workouts (this week vs your weekly goal, streak), Food (calories on fully logged days, protein days, logging streak), how sleep shapes your next day, best/worst day, and week / month Trends charts
- **Dark mode**: You → Display → Appearance (System, the default, Light or Dark). The widgets follow the same setting
- **Widgets**: Quick log (medium: average sleep this week, km walked today and a day this week, each against last week at the same point, and today's food calories against your plan ("Nothing logged yet" until you log); one row of buttons for your two usual activities, −30 / +30 min of last night's sleep and the mic to dictate food), Food, My dishes, Vita Score (small, medium, lock-screen circular) and Today (small, medium, lock screen circular/rectangular/inline)

## Build
Requires Xcode 16+ (Xcode 26 enables Liquid Glass) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open Vita.xcodeproj
```

Set your Team in Signing & Capabilities for both targets. HealthKit and the App Group `group.com.lucaspons.vita` need a paid developer account on device.

### AI features: voice + AI food logging
Dictating meals and AI estimates need AI features (You → AI features), unlocked one of two ways:
- **Subscription** (`com.lucaspons.vita.pro.monthly`, €4.99/month, StoreKit config in `Configuration/Vita.storekit`; the product id is from when it was called Vita Pro).
- **Your own OpenAI API key** (You → AI features → Your own OpenAI key, `OwnKeyView`). Kept only in the iPhone's Keychain (`ownOpenAIKey`); the iPhone then calls OpenAI directly (`Vita/Services/OpenAIDirect.swift`), so the key never reaches Vita's server and there's no daily cap. Saving it first checks it with OpenAI (`GET /models/{model}`). A refused key or an account out of credit is shown in the log sheet and in You. With both, the subscription is used. `OpenAIDirect` repeats the function's models, prompt and JSON schema: change both together.

Subscription details: The app sends the signed StoreKit 2 transaction to Vita's hosted AI (`supabase/functions/analyze-meal`, URL in `VITA_API_URL` in `project.yml`); the function verifies it with Apple's root certificate and only then calls OpenAI (daily fair-use cap `PRO_DAILY_LOGS`, default 60). Voice logs send the recording as base64 m4a (`audio`, up to ~2 min) plus the phone's local date (`today`); the function transcribes it (`OPENAI_TRANSCRIBE_MODEL`, default `gpt-4o-mini-transcribe`), then extracts meals with a strict JSON schema (`OPENAI_MODEL`, default `gpt-4o-mini`), each with an optional `date` within the last 14 days, and answers `422 no_food` when there's no food in it. Audio is never stored. Without a verified, active subscription or an own key it answers `402 pro_required` and the app falls back to the built-in food list. Exception: estimating calories for a saved dish (You → My dishes, "Estimate calories and macros") uses the AI for everyone, `FREE_DISH_DAILY` (default 30) a day without Pro. Vita's own OpenAI key lives only in the function's secrets.

Server: `supabase start && supabase functions serve analyze-meal --env-file supabase/functions/.env` locally; deploy with `supabase db push` and `supabase functions deploy analyze-meal`, secrets `OPENAI_API_KEY` (required), `APP_APPLE_ID` (required for App Store / TestFlight-production receipts), `ALLOW_XCODE_PURCHASES=true` only on a dev project (Xcode StoreKit transactions are unsigned, so this lets anyone claim Pro).

### Launch arguments
- `-demo` — seeds 30 days of sample meals, walking and sleep (useful in the Simulator, which has no Health data)
- `-reset` — wipes stored data and shows onboarding again
- `-onboardingStep dishes` — starts onboarding on that step (with `-voiceDemo`, sample dishes instead of the mic and the server)
- `-appearance dark` / `light` — forces an appearance for this launch without changing the saved setting (screenshots)
- `-nudgeTest` — sends a meal and a walking reminder within ~10 s to check notification actions
