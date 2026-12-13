# Vita

A minimalist, proactive health companion for iOS: tell it what you ate by voice, it reads your steps and sleep from Apple Health, and it tells you what to do next (what to eat before each meal, when to move, when to go to bed). A "busy period" mode shifts the focus to sleep.

## Features
- One-question-per-screen onboarding (sex, age, height, weight, goal, pace, workouts, daily schedule, focus) → personal plan (kcal + macros, steps, sleep window)
- **Today**: "Next up" coach card, calories + macros, steps and sleep rings, today's meals
- **My dishes by voice**: say all your usual dishes in one go ("breakfast is oatmeal or toast with egg, lunch…"); the food AI splits and estimates them in one request, you untick any you don't want, set which meals each is for (it can be several) and fix numbers before adding them
- **Voice food logging** (on-device speech → OpenAI estimate, or an offline food list fallback). Typing also works.
- **Vita Score**: one 0–100 number for the day from sleep, activity and food (sleep counts double in a busy period), with a trend vs your week
- **Proactive reminders** that react to what actually happened: meal reminders disappear once that meal is logged or skipped, the step nudge only fires when you're behind, wind-down comes earlier after a short night. Actions: *Log by voice*, *Skip this meal*, *Remind me later*. Meal times adapt to when you actually log.
- **Background updates**: Apple Health background delivery (steps hourly, sleep immediately) and iOS background refresh re-plan reminders and refresh widgets without opening the app
- **Busy period**: earlier bedtime, lower step goal, no calorie cut
- **Stats**: a "Focus this week" card naming the one thing to work on (sleep, walking and food first, workouts once those are on track), then Sleep (average, nights on goal, sleep debt), Walking (steps a day, days on goal, best day), Workouts (this week vs your weekly goal, streak), Food (calories on fully logged days, protein days, logging streak), how sleep shapes your next day, best/worst day, and week / month Trends charts
- **Dark mode**: You → Display → Appearance (System, the default, Light or Dark). The widgets follow the same setting
- **Widgets**: Vita Score (small, medium, lock-screen circular) and Today (small, medium, lock screen circular/rectangular/inline)

## Build
Requires Xcode 16+ (Xcode 26 enables Liquid Glass) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open Vita.xcodeproj
```

Set your Team in Signing & Capabilities for both targets. HealthKit and the App Group `group.com.lucaspons.vita` need a paid developer account on device.

### Optional: AI food estimates
Food AI order: the user's own OpenAI key (You → Food AI, stored in the Keychain) → Vita's hosted AI (`supabase/functions/analyze-meal`, set `VITA_API_URL` in `project.yml`) → built-in food list. A whole list of dishes said in My dishes → *Add several by voice* is one request and counts as one log. The hosted AI gives each device `FREE_LOGS` (default 50) free logs, then offers Vita Pro (`com.lucaspons.vita.pro.monthly`, €4.99/month, StoreKit config in `Configuration/Vita.storekit`) or the own-key option.

Server: `supabase start && supabase functions serve analyze-meal --env-file supabase/functions/.env` locally; deploy with `supabase db push` and `supabase functions deploy analyze-meal`, secrets `OPENAI_API_KEY` (required), `APP_APPLE_ID` (for production receipts), `ALLOW_XCODE_PURCHASES=true` only on a dev project.

### Launch arguments
- `-demo` — seeds 30 days of sample meals, steps and sleep (useful in the Simulator, which has no Health data)
- `-reset` — wipes stored data and shows onboarding again
- `-appearance dark` / `light` — forces an appearance for this launch without changing the saved setting (screenshots)
- `-nudgeTest` — sends a meal and a steps reminder within ~10 s to check notification actions
