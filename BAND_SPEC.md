# Band support: feature spec (beta)

Goal: Vita does everything the DuckDik Health app does with the Sense band (H59 family), on top of what Vita already has.

**Status of this document:** draft, 23 December 2026. Nothing here has been verified against the band yet.

- The feature list comes from screenshots of the app and public pages on duckdik.com (listed at the end). Screens nobody has opened yet may hide more; see [Open questions](#9-open-questions).
- The band protocol comes from community reverse-engineering notes.
- **The formulas are Vita's own proposals.** We found no published formulas from DuckDik. Their privacy policy says health calculations run in their app.
- Use our own names, wording and design. Copy features, not their text or artwork.
- Scores are wellness indicators, never diagnoses. Every score screen says so.

Status marks: ✅ in Vita · 🟡 partly in Vita · ⬜ missing

## 1. What the band gives us

The band has an optical (PPG) sensor and a 3-axis accelerometer. It stores about 7 days.

| Data | Resolution | Command (per community notes) | Notes |
|---|---|---|---|
| Heart rate | 5 min | `0x15` | Logging must be on at a 5-minute interval (`0x16`) |
| HRV (ms) | 30 min | `0x39` | Computed on the band. RMSSD or SDNN: unknown |
| Stress | 30 min | `0x37` | Computed on the band. Scale to verify |
| Sleep stages (light, deep, REM, awake) | per night | bulk `0x27` | Computed on the band. May need a login step |
| SpO2 | hourly min and max | bulk `0x2A` | |
| Steps, calories, distance | 15 min | `0x43` | |
| Live HR, SpO2, stress | on demand | `0x69` / `0x6A` | Live HRV value is not decoded |
| Battery, charging | on demand | `0x03` | |
| Profile (age, sex, height, weight), goals | write | `0x0A`, `0x21` | |
| Set time | write | `0x01` | The reply lists what the band supports |

**Not available or unknown**

- Alarms, phone notifications on the band, do not disturb: **no known command**. Needs a Bluetooth capture of DuckDik doing each one.
- Vibration (`0x50`): untested.
- Skin temperature and breathing rate: not on this model (DuckDik lists them for the Sense Pro).
- Blood pressure: the notes report no real stored readings. Do not generate values.
- GPS: none on the band. Use the iPhone's.

**Important:** 5-minute heart rate values cannot produce HRV. HRV needs the time between individual beats, which only the band sees. So Vita reads the band's HRV and stress values and does not recompute them.

## 2. Sync requirements

1. Pair from Vita: scan, or ask iOS for an already connected band. The band accepts one app at a time, so DuckDik must be closed.
2. On first pairing: set time, read capabilities, write the profile, turn on 5-minute HR logging.
3. Sync on app open and on pull-to-refresh. Fetch every day since the last successful sync (max 7).
4. Try background sync (`bluetooth-central` background mode). iOS does not guarantee timing, so never promise "live".
5. Store raw samples on the phone, keyed by time and type, so re-syncing never duplicates. Keep the raw bytes while decoding is unproven.
6. Recompute scores from stored samples, so a formula change applies to history.
7. Show last sync time, battery, and a clear state for: not found, held by another app, partial sync, no sleep saved.
8. Optionally write sleep, heart rate, SpO2, steps and workouts to Apple Health. Avoid counting steps twice with the iPhone.

## 3. How each number is calculated (Vita v1)

All thresholds and weights below are starting values to tune with real data.

### Shared definitions

- **Night values.** Resting HR = lowest 30-minute average during sleep. Night HRV = mean of ln(HRV) over the sleep window.
- **Baseline.** Mean and standard deviation of the last 28 nights. `z = (today − mean) / sd`, with a minimum sd so tiny changes don't swing scores.
- **Calibration.** Under 4 nights: no baseline scores. 4 to 13: marked "provisional". 14 or more: personal ranges. Show "day N of 14".
- **Max HR** = 208 − 0.7 × age. **Heart rate reserve** `HRR = (HR − resting) / (max − resting)`.
- **Missing data** never counts as zero. Drop the part and rescale the other weights.

### Stress (0–100) ⬜

- **Source:** the band's value every 30 minutes. In principle it reflects how small the variation between heartbeats is compared with rest.
- Ignore slots with more than 300 steps: movement looks like stress.
- Bands: 0–29 calm, 30–59 balanced, 60–79 activated, 80+ very activated.
- Personal range after 14 days. Offer guided breathing after two high slots in a row.
- To verify: the band's scale, and how it compares with what DuckDik shows.

### Sleep score (0–100) 🟡

Vita has hours only, entered by hand.

| Part | Weight | 100 points when |
|---|---:|---|
| Duration vs. goal | 50 | asleep ≥ goal (linear below) |
| Efficiency (asleep / in bed) | 20 | ≥ 90 %; 0 at 70 % |
| Deep share | 10 | 13–23 %; −5 per point outside |
| REM share | 10 | 20–25 %; −5 per point outside |
| Bedtime regularity, 7 nights | 10 | spread ≤ 15 min; 0 at 90 min |

Also show: hypnogram, bed and wake times, naps (band support unknown). Manual entry stays as the fallback and wins when the user edits a night.

### Recovery (0–100, set on waking) ⬜

- HRV part = `70 + 20 × z(ln HRV)`, clamped 0–100.
- Resting HR part = `70 − 20 × z(resting HR)`, clamped 0–100.
- **Recovery = 0.40 HRV + 0.25 resting HR + 0.35 sleep score.**
- Needs sleep plus at least one of HRV or resting HR.

### Strain (0–100, grows through the day) ⬜

- For each 5-minute HR sample: zone weight 1 (50–59 % HRR), 2 (60–69), 3 (70–79), 4 (80–89), 5 (90+), else 0.
- `load = Σ (5 min × zone weight) + 3 × (steps / 1000)`
- **Strain = 100 × (1 − e^(−load / 150))**, so each extra effort adds a bit less.

### Energy (0–100, live) ⬜

No sensor measures energy. It is a running balance, replayed from wake-up in 30-minute slots:

- Start at today's Recovery (70 if there is none, marked "estimate").
- Each awake slot: subtract 1.5, plus `3 × max(0, stress − 30) / 70`, plus `0.15 × load in that slot`.
- Calm and still (stress under 25, few steps): add 1.
- Nap: add `20 × minutes / 90`, at most 20.
- Clamp to 5–100. Show the curve and the main reason for drops.

### Heart, HRV, SpO2 🟡/⬜

Show latest value, day chart, resting HR, and the personal range (mean ± 1 sd) after 14 days. SpO2: hourly min and max, and the night average.

### Steps, distance, calories 🟡

Vita has walking distance from Apple Health.

- Steps from the band, goal default 10,000.
- Distance = steps × stride (0.415 × height for men, 0.413 for women), with a calibration setting.
- **Energy burned = rest + movement + exercise.**
  - Rest: BMR (Mifflin-St Jeor) × fraction of the day elapsed.
  - Movement: about 0.5 kcal × kg × km, outside workouts.
  - Exercise: from HR during workouts (Keytel 2005), or MET values without HR.

⬜ **Pending: add logged workouts to calories burned.** Today a workout doesn't change the figure, which comes from the band only. For each workout, add only what its estimate has above the band's calories during the same time, so nothing counts twice. Applies to the daily total, the hourly chart and the 7-day chart. Needs the workout's start time to be roughly right.

### Training and fitness 🟡/⬜

- Weekly active minutes vs. goal (default 150). Vigorous minutes count double.
- Training load: average daily load over 7 days ÷ average over 28 days. Under 0.8 low, 0.8–1.3 steady, over 1.5 high jump. Show after 10 days. This ratio is debated in research, so present it as a hint.
- Fitness: VO2max estimate = 15.3 × max HR / resting HR (Uth 2004), after 7 nights. Very rough, and validated on a narrow group. Show the trend more than the number.

### Internal clock ⬜

From the usual wake time W (median of 14 days): focus W+1 h to W+3.5 h, thinking work W+3 h to W+6 h, physical W+8 h to W+11 h, wind down in the 2 h before bed. Label "general estimate" without sleep data.

### Environmental health ⬜

- Temperature, feels-like, UV, humidity, wind. Use Apple WeatherKit (check Open-Meteo's commercial terms if preferred).
- Climate risk 0–100 = highest of: heat `(feels − 27) / 13`, cold `(5 − feels) / 20`, UV `uv / 11`, wind `(km/h − 30) / 50`, each × 100 and clamped.
- Approximate location only. Alerts for strong heat or cold.

### Tags and insights ⬜

Tags: screens at bedtime, intense workout, alcohol, late dinner, stressful day, custom. After 14 days, and at least 5 days with and 5 without a tag, compare the next night's sleep and recovery. Show only differences of 5 points or more, worded as "goes with", not "causes".

## 4. Screens and features

### Home dashboard

| Feature | Status | Requirement |
|---|---|---|
| Greeting, band battery | 🟡 | Add battery and sync state |
| Today's status: Recovery, Energy, Strain | 🟡 | Vita Score exists; add the three rings (§3) |
| Learning your pattern (N of 14) | ⬜ | Progress card |
| First-week guide | ⬜ | Day 1 steps and HR, day 2 sleep and recovery, day 14 ranges |
| Cards: sleep, heart, HRV, stress, SpO2, steps | 🟡 | One card each with detail screen and history |
| Guided breathing | ⬜ | 1-minute paced breathing with progress dots |
| Activities | 🟡 | Vita logs workouts; add live start/stop with HR and phone GPS. DuckDik advertises 170+ sport types |
| Suggest saving a workout nobody started | 🟡 | Runs from band data (Apple Health distance on days without it) are offered on Home; walks only with the setting on. Band heart rate and steps come with sync |
| Training and fitness cards | 🟡 | §3 |
| Energy balance | 🟡 | §3 |
| Internal clock, environmental health | ⬜ | §3 |
| Today's log (tags) | ⬜ | §3 |
| Family plan card | ⬜ | Invite a member |
| Move, hide and show cards | ⬜ | Long-press to reorder; settings list |
| Mood check-in (5 faces) | ⬜ | Once a day; feeds coach and insights |

### Coach

| Feature | Status | Requirement |
|---|---|---|
| Suggestions | 🟡 | "Next up" exists |
| Chat by text and voice, in the user's language | ⬜ | Replies in text |
| History, new chat, notes | ⬜ | The notes button's purpose is unconfirmed |
| Training, rest and recovery plans | ⬜ | Plans show in Activities |
| Daily morning summary and diary | ⬜ | Plain-language explanation of the night |
| Help with sync problems, open a support request | ⬜ | |

The coach receives daily summaries, never raw signals, and only after consent. Vita's current consent text says Apple Health data is not sent, so it must change.

### Device

| Feature | Status | Requirement |
|---|---|---|
| Pair, rename, model, ID, last sync, battery | ⬜ | §2 |
| Notifications, alarm, do not disturb | ⬜ | Blocked: protocol unknown (§1). Interim alarm: iPhone notification |
| Units | 🟡 | Vita has metric and imperial |
| External chest strap | ⬜ | Standard Bluetooth Heart Rate service (`180D`) |
| "DuckDik Care" | ⬜ | Contents unknown |

### Profile and settings

| Feature | Status | Requirement |
|---|---|---|
| Personal data, photo | 🟡 | Add name, date of birth, photo |
| Steps and distance calibration | ⬜ | §3 |
| Pets ("walk the dog" uses the name) | ⬜ | |
| Daily routine, how you walk, medicines | ⬜ | Medicine reminders with taken / missed log |
| Calendar (optional) | ⬜ | Read events so the coach knows the day |
| Language | ⬜ | DuckDik offers about ten; start with English and Spanish |
| Appearance | ✅ | |
| Reminders: moving, water, medication, pulse | 🟡 | Vita has one daily check-in |
| Cycle and menopause tracking (optional) | ⬜ | Phase, predictions, symptoms; stays opt-in |
| Nutrition and calories | ✅ | Vita logs meals itself; MyFitnessPal import via Apple Health is extra |
| Communications preferences | ⬜ | Only if we send email |
| Year in review cards | ⬜ | Shareable |
| Redeem code, refer and earn | ⬜ | Needs a shop or App Store offer codes; business decision |
| Export data (CSV), delete account | ⬜ | Deletion is required by Apple once accounts exist |

### Family

Needs accounts and a server. Up to 4 members. The person wearing the band chooses what to share and can stop at any time.

- Shared: traffic-light status, energy, recovery, strain, sleep scores, a short text, activity, medicines, band battery. No raw signals.
- Alerts: no morning activity by their usual time (ask them first, then tell family), unusual change in routine or walking, low band battery, strong heat or cold.
- Weekly summary on Sunday, 30-day charts, weekly challenges (steps, nights of 7 hours).

### Integrations and account

| Feature | Status |
|---|---|
| Apple Health read | 🟡 walking distance only; add sleep, HR, weight, nutrition, workouts |
| Apple Health write | ⬜ |
| Strava, TrainingPeaks, FitnessSyncer | ⬜ |
| AI assistant connector (read-only daily summaries over MCP) | ⬜ |
| Sign in (Apple, Google, email), cloud backup | ⬜ Offering Google means also offering a private option such as Apple |
| Widgets | ✅ extend with Recovery, Energy, Strain |

## 5. Vita features to keep

Voice and typed meal logging with macros, foods you don't eat, hand-entered sleep, activity presets, busy period, Vita Score, Next up, Stats and trends, widgets, Dark mode, subscription or own OpenAI key.

Open decision: Vita Score and Recovery overlap. Suggestion: keep Vita Score for what you *did* today, and Recovery for how your body *is*.

## 6. Privacy and store rules

- Band data stays on the phone by default. Server upload only for family, coach and backup, each with its own consent.
- Update the permission texts, `PrivacyInfo.xcprivacy`, the privacy policy and the App Store data labels.
- No medical claims. No blood pressure values.
- Before shipping to other users, get a legal check on using the band's protocol, and do not use DuckDik's name as if Vita were theirs.

## 7. Build order

| Phase | Delivers | Done when |
|---|---|---|
| 0 | Debug "Band test" screen (built) | Battery matches DuckDik; sleep bytes received |
| 1 | Pairing, sync, local storage | 7 days sync with no duplicates; values match DuckDik |
| 2 | Sleep, heart, HRV, stress, SpO2, steps cards | Same night shows the same stages as DuckDik |
| 3 | Recovery, Energy, Strain, baselines | 14 days of real use reviewed |
| 4 | Activities, training, breathing, tags, clock, weather | |
| 5 | Coach, routine, medicines, reminders, cycle | |
| 6 | Accounts, family, integrations, export | |

Phases 1 to 3 depend on phase 0 passing.

## 8. Phase 0 checks

1. Services `6E40FFF0…` and `DE5BF728…` exist.
2. Battery reply matches the DuckDik Device screen.
3. Sleep request returns data, with or without a login step.
4. One night decoded matches DuckDik's stages.
5. Stress and HRV history match DuckDik's values.

## 9. Open questions

- Are we working with DuckDik? If so, ask for their SDK, protocol and formulas; most unknowns here disappear.
- Screens not yet seen: each card's detail view, Device → Notifications and Alarm, DuckDik Care, Your day-to-day, the coach's notes button, all-activities list.
- Band protocol for alarm, notifications, do not disturb, live workouts.

## Sources

- [DuckDik support](https://duckdik.com/sense/) · [product page](https://duckdik.com/shop/duckdik-sense/?lang=en) · [family plan](https://duckdik.com/en/familia/) · [AI connector](https://duckdik.com/en/ia/) · [privacy policy](https://duckdik.com/privacy/)
- DuckDik blog: [recovery](https://duckdik.com/blog/en/how-a-band-knows-if-you-have-recovered/) · [stress](https://duckdik.com/blog/en/how-your-wristband-knows-you-are-stressed/) · [sleep stages](https://duckdik.com/blog/en/how-your-band-guesses-deep-sleep-or-rem/)
- Band protocol: [H59 protocol notes](https://github.com/guidojacoo/bandinha/blob/HEAD/docs/BLE_PROTOCOL.md) (no license file: read for facts, write our own code)
