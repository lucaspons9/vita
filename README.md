# Vita

A minimalist, proactive health companion for iOS: tell it what you ate by voice, it reads your steps and sleep from Apple Health, and it tells you what to do next (what to eat before each meal, when to move, when to go to bed). A "busy period" mode shifts the focus to sleep.

## Features
- One-question-per-screen onboarding (sex, age, height, weight, goal, pace, workouts, daily schedule, focus) → personal plan (kcal + macros, steps, sleep window)
- **Today**: "Next up" coach card, calories + macros, steps and sleep rings, today's meals
- **Voice food logging** (on-device speech → OpenAI estimate, or an offline food list fallback). Typing also works.
- **Vita Score**: one 0–100 number for the day from sleep, activity and food (sleep counts double in a busy period), with a trend vs your week
- **Proactive reminders** that react to what actually happened: meal reminders disappear once that meal is logged or skipped, the step nudge only fires when you're behind, wind-down comes earlier after a short night. Actions: *Log by voice*, *Skip this meal*, *Remind me later*. Meal times adapt to when you actually log.
- **Background updates**: Apple Health background delivery (steps hourly, sleep immediately) and iOS background refresh re-plan reminders and refresh widgets without opening the app
- **Busy period**: earlier bedtime, lower step goal, no calorie cut
- **Stats**: week / month charts for Vita Score, sleep, steps, calories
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
Paste an OpenAI key in the app under **You → Food AI**, or for development create `Secrets.xcconfig` (git-ignored) with `OPENAI_API_KEY = sk-...` and set it as the project's base configuration.

### Launch arguments
- `-demo` — seeds 30 days of sample meals, steps and sleep (useful in the Simulator, which has no Health data)
- `-reset` — wipes stored data and shows onboarding again
- `-nudgeTest` — sends a meal and a steps reminder within ~10 s to check notification actions
