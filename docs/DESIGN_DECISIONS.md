# Design decisions

Notes from the design session of 2026-12-30. Nothing here is implemented yet.

## Home

**Principle:** Home is about today. History belongs in Stats. A little comparison with the past is fine when it helps read today.

### 1. Heart card follows the appearance
- **Decision:** in light mode the top (heart) card has a white background. Today it is dark in both modes.
- **Code:** `Vita/Views/Today/HeartCard.swift` hardcodes white text, grid lines and scrub marks; `Palette.hero` in `Shared/Palette.swift` is dark in light and dark. Both need light values.
- **Check when building:** the selected day and the connector that join the card to the week strip, the sleep-night shading, the band status, and `RecoveryCard` if it uses the same fill.
- **Open:** should the page behind the cards also turn white (it is light grey now)?

### 2. Heart chart shows today only, with a readable scale
- **Decision:** the chart runs from midnight to midnight of the day shown, not the past 24 hours. At 12:00 the line reaches the middle and the right half is empty.
- **Decision:** a clear heart-rate scale on the left, and hours that are easy to read along the bottom.
- **Today:** scale on the right, hour labels every 4 h, rolling 24 h window (`HeartDay.start` / `end`, `HeartCard.chart`).
- **Confirmed:** fixed axis, the chart fills in through the day.
- **Proposed, not decided:** label 00, 06, 12, 18, 24; the night starts at the left edge (the part before midnight is not drawn).

### 3. Heart card values need to mean something (open)
- **Problem:** a line, the number, "Resting" and the usual range don't tell you whether today is good or what to do.
- **Options:** (a) a one-line verdict; (b) a faint "usual day" line behind today's; (c) a small chart below, inside the card.
- **Note:** the Recovery card (swipe from the heart card) already charts resting heart rate over 7 nights.

### 4. Recovery score must explain itself (open)
- **Problem:** "75" alone doesn't say if that's good or bad.
- **Today:** 0–100 = HRV 40% + resting heart rate 25% + sleep 35% (`Vita/Models/Recovery.swift`). Heart parts score 70 at your usual, ±20 per standard deviation.
- **Proposed, not decided:** show "/ 100", a word and colour (Low under 55, Fair 55–64, Good 65–79, Great 80+), and one line naming what moved it.

### 5. Suggestions (wanted, design open)
- **Decision:** Vita should suggest what to do, not only show numbers (e.g. "good day to train", low on calories today or this week).
- **Open:** where and how the message appears: a line under the score, a tip box in the card, or one shared place for all suggestions.

### 6. Home leads with one verdict (decided)
- **Decision:** a clear hero at the top of Home says how today is going and what to do. The cards below are the evidence for it.
- **Follows from it:** the recommendation does not live in a swipeable second card; the heart card becomes one card among equals.
- **Replaces:** the placement question in 5, and the heart card being Home's top card (its changes in 1 and 2 still apply).
- **Personalised:** advice is based on your own usual and your goals.
- **Open:** what the hero contains, what it shows without band data, and what happens to the swipeable Recovery card.

### 7. The hero is a coach (direction, design open)
- It sums up the day and gives the main suggestions, showing what went well as well as what is missing.
- Little text. Layout still to be designed; fixed or sliding suggestions is open.
- Below it: heart rate, sleep, food, activity.
- HRV and stress go on the Body card (see 9).

### 8. Hero shows three verticals (decided)
- **Recovery, Activity, Food.** Very clear and nice-looking, with a message or actions. Display still open.
- Recovery = sleep + body signals (resting heart rate, HRV).

### 9. Cards below the hero (open)
- Four cards, in this order: **Body** (heart rate, HRV, stress), **Sleep**, **Activity**, **Food**. Titles and contents still to refine.
- **Proposed, not decided:** each card has one number, one short verdict, one chart; adding happens only from +.
- **Problem:** the Activity card has its own add buttons, close to the + button in the bottom menu. Two ways to add on one screen.

- **Decision:** each card has a "more info" arrow at the top right that opens its detail.
- **Activity:** shows steps (see Data source rule). Calories burned appear in the detail. (Steps and calories burned need the data source wired in, and the goal changes from km to steps.)

- **Food:** calories and protein only, each a progress bar against the goal, with one headline ("950 kcal left"). Add food with a small + button on the card, not a full-width "Dictate" button.
  - Detail: today's meals (editable), carbs and fat, last 7 days, what you eat most.

- **Adding:** Food and Activity each have a small, easy + on the card, as well as the bottom menu. This replaces the "problem" above. Body and Sleep have no +, since they are measured.
  - **To confirm:** without the band, sleep still needs a way to correct the hours (in the detail).

- **Sleep:** keep today's card (last night's stages, time slept and totals per stage). Add a sleep quality score out of 100, smaller than the total but visual. Arrow to detail; no +.
  - Detail, uncluttered: last night larger with bed and wake times; last 7 days (or month): bars for time slept, with a line of connected dots on top for each night's quality score; one line on bedtime consistency; the score's parts and how it is computed.
  - Score: reuse `Recovery.sleepScore` (hours vs goal 50, time asleep in bed 20, deep 10, REM 10, bedtime regularity 10). These are Vita's own weights; there is no official standard.
  - Without the band: the card falls back to hours, with Edit in the detail. No stages or score.

### 10. Cards can be reordered (decided, to build)
- Press and hold a card on Home, then drag it up or down. The section titles update to match.
- The order is personal and saved. Related code: `Vita/Views/Profile/HomeOrderView.swift`, `HomeSection.swift`.
- **To confirm:** whether the hero stays fixed at the top.

### 12. Goals in You (decided)
- **Goals** is one item in the You list. Opening it shows a slider for each goal, steps included.
- Stats has an easy button that goes straight to You → Goals.

### 13. You page order (decided)
A short list, each row opening its own page:
1. **Goals:** sliders for calories, steps, sleep and workouts. Protein, carbs and fat follow calories.
2. **About you:** goal type, weight, how active you are, sleep times, foods you don't eat.
3. **Your activities**
4. **Notifications**
5. **Band**
6. **Appearance**
7. **AI and subscription**
8. **Data and privacy**

Remove the "Home order" setting (cards are reordered on Home, see 10).

### To do later
- Tapping the hero opens a Coach screen. To be designed.
- **Onboarding: a goals page you can edit.** The existing last page ("Your plan is ready", `PlanReadyStep`) comes after the personal questions and already shows calories, walking, workouts and sleep. Make each goal editable, with the worked-out value as the default, so you can just continue. Walking becomes **steps per day**. Each value is changed with a smooth slider, or left as it is. People already onboarded keep the worked-out value and need a way to change goals in You.
- **Chat on Stats** (whatever Stats ends up looking like): a text field just above the bottom menu, as in the Claude or ChatGPT iPhone apps. Tap it to type or talk to an assistant that has the context of all your data. The move into the chat, by text or voice, should be very smooth.
  - Check when building: it sends health data to the AI, so it needs consent (see `AIConsent.swift`) and an update to the privacy text.

### 11. Band button and status dot (decided)
- A band icon at the top of Home (no new tab) opens the device page: connect, sync, settings. It must look good.
- A small coloured dot below the icon, with no loading or error messages on Home:
  - **Yellow:** looking for the band, connecting or syncing. This is the default, including on app open.
  - **Green:** data loaded recently.
  - **Red:** only when it really cannot connect, after trying. Never while still searching.
- The starting colour comes from the real connection state, not hardcoded.
- **Confirmed:** "recently" means the last 15 minutes; red after about 30 seconds of retries.
- Proposed, not decided: with no band paired, show "Connect your band"; give the dot a VoiceOver label.
- **Battery:** a ring around the band icon, shown only when the battery is low (proposed: under 20%) or charging. When the ring shows, the status dot sits inside it. The exact percentage is on the device page. Needs battery reading (`0x03`).
- Code today: `BandStatus.swift`, `BandSync.swift` (10 s connect timeout).

## Band data
- Read today: heart rate, HRV, stress, sleep stages (`BandSync`).
- Not read yet: steps, calories and distance (every 15 min, `0x43`), SpO2 (hourly), live readings, battery. Steps and calories are needed for the Activity card (see 9).
- Frequencies and commands: `BAND_SPEC.md` section 1.

### Data source rule (decided)
- The band is the source of truth. Read everything it gives, including steps, calories and distance.
- Without the band, fall back to Apple Health.
- **Never mix or add the two.**
- **Proposed detail:** one source per day. If the band has data for a day, use only the band; otherwise only Apple Health. Label the source.
- **Step goal:** no new number. Use the plan's walking goal from onboarding (`Plan.walkMeters`), converted at about 1,400 steps per km (`Plan.swift`: 7,000 steps ≈ 5 km), rounded to the nearest 500.
- **Weight:** not added to the + button.
- **Activity uses steps only, for now. No estimated distance.** This replaces the distance default and the steps/distance switch in 9.

## Stats
- **Purpose:** Home is today's results; Stats is what to improve.
- **Chat bar:** always visible while scrolling Stats, with a short placeholder like "Ask about your stats". No separate card promoting the chat.
- **Order (decided), top to bottom:**
  1. Period switch: week, month, three months.
  2. **Progress:** a row each for body, sleep, activity and food, with a trend line and arrow; tap for that card's detail.
  3. **Connections** (name to be chosen): two or three findings linking areas, each with a tiny chart.
  4. **Work on this:** the one area furthest from its goal, why, and one step. (`Insights.focus` already picks it.)
  5. **Going well:** a short positive line.
  6. **Long term:** slow trends such as resting heart rate and sleep score.
- Always visible: the chat bar. Also an easy link to You → Goals.
