# Vita

A minimalist, proactive health companion for iOS: tell it what you ate by voice, it reads your steps and sleep from Apple Health, and it tells you what to do next (what to eat before each meal, when to move, when to go to bed). A "busy period" mode shifts the focus to sleep.

## Features
- One-question-per-screen onboarding (sex, age, height, weight, goal, pace, workouts, daily schedule, focus) → personal plan (kcal + macros, steps, sleep window)
- **Today**: "Next up" coach card, calories + macros, steps and sleep rings, today's meals
- **Voice food logging** (on-device speech → OpenAI estimate, or an offline food list fallback). Typing also works.
- **Proactive reminders**: before breakfast/lunch/dinner with a meal idea and calorie target, evening wind-down, afternoon step check. Re-planned every time the app opens.
- **Busy period**: earlier bedtime, lower step goal, no calorie cut
- **Stats**: week / month charts for sleep, steps, calories
- **Widgets**: home screen (small, medium) and lock screen (circular, rectangular, inline)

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
