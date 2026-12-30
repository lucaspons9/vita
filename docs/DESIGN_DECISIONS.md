# Design decisions

From the design session of 2026-12-30. **Nothing here is implemented yet.**

**For agents building from this:** build what is marked **Decided**. **Proposed** is a suggestion that was not confirmed, and **Open** is not settled: ask before building either.

## 1. Principles
- **Home** is today's results. A little comparison with the past is fine when it helps read today.
- **Stats** is history and what to improve.
- Clear at a glance, little text, elegant, not cluttered.
- Scores must show how they are computed, not just a number.
- Advice is personal: based on your own usual and your goals.

## 2. Home

### 2.1 Layout
**Decided**
- A hero at the top, then four cards: **Body, Sleep, Activity, Food**.
- Each card has a "more info" arrow at the top right that opens its detail.
- Press and hold a card to drag it up or down. Section titles update to match. The order is saved.
- The top card follows the appearance: in light mode it has a white background (today the heart card is dark in both modes).

**Proposed**
- Each card shows one verdict, one chart and at most three numbers.
- The hero stays fixed at the top.

**Open**
- Light mode colours: keep the background and give the cards a different colour. Which colour, and whether the background meant is today's light grey or white, is still to confirm. Check it against the white top card above.

### 2.2 Hero
**Decided**
- Three verticals: **Recovery, Activity, Food**. Recovery combines sleep and body signals.
- It works as a coach: it sums up the day and gives suggestions, showing what went well as well as what is missing.

**Without the band (decided)**
- The hero shows only Activity and Food (no Recovery), and the Body card is hidden.

**Proposed**
- Layout: three circles with a short message below (alternatives drawn: message first with bars, or one combined ring).
- Advice follows the time of day ("Have protein at lunch", not "you're behind" at 9 am).

**Open**
- Final look.
- Recovery wording: "75 / 100", a word and colour (Low under 55, Fair 55–64, Good 65–79, Great 80+) and one line on what moved it. The cut-offs are not validated.
- Where the Recovery breakdown lives. Proposed: tap the Recovery value, which replaces today's swipeable Recovery card.

For reference, Recovery today is HRV 40%, resting heart rate 25%, sleep 35% (`Vita/Models/Recovery.swift`). The heart parts score 70 at your usual. The weights are Vita's own.

### 2.3 Body card
**Decided**
- Holds heart rate, HRV and stress.
- The heart chart covers **today only**, midnight to midnight, filling in through the day (at 12:00 it is half full).
- Heart-rate scale on the left, hours that are easy to read along the bottom.
- No + button.

**Proposed**
- A verdict ("All normal"), the chart, and three numbers: resting heart rate, HRV, stress, each against your usual.
- Hour labels 00, 06, 12, 18, 24. The night is shaded from the left edge; the part before midnight is not drawn.
- A faint "usual day" line behind today's.
- (Without the band this card is hidden: decided, see 2.2.)

**Code:** `HeartCard.swift` hardcodes white text, grid and scrub marks and uses a rolling 24 h window (`HeartDay.start` / `end`). `Palette.hero` needs light values. Also check the selected day and its connector to the card, sleep shading and band status.

### 2.4 Sleep card
**Decided**
- Keep today's look: last night's stages, time slept and totals per stage.
- Add a **sleep quality score out of 100**, smaller than the total but visual.
- No + button.
- Detail: compares the last 7 days, with bars for time slept and connected dots on top for each night's quality. It explains how quality is computed. No clutter.

**Proposed**
- Detail also shows last night larger with bed and wake times, a month view, and one line on bedtime consistency.
- Score reuses `Recovery.sleepScore`: hours against goal 50, time asleep in bed 20, deep 10, REM 10, regular bedtime 10. These are not an industry standard.
- Without the band: hours only, with Edit in the detail. No stages or score.

### 2.5 Activity card
**Decided**
- Shows **steps only** for now. No estimated distance.
- A small, easy + on the card (and the bottom menu still works). This replaces the large activity buttons.
- Calories burned appear in the detail.

Calories burned are an estimate, even from the band.

### 2.6 Food card
**Decided**
- Calories and protein only, each a progress bar against the goal.
- A small + on the card, not a full-width "Dictate what you ate" button.
- Detail: today's meals, carbs and fat, last 7 days, what you eat most.

**Proposed**
- Headline such as "950 kcal left". The + sits bottom right and opens voice logging.
- Meals are editable in the detail.

## 3. Band

### 3.1 Band button
**Decided**
- A band icon at the top of Home (no new tab) opens the device page: connect, sync, settings. It must look good.
- A small dot below the icon. No loading or error messages on Home.
  - **Yellow:** looking, connecting or syncing. The usual state on app open.
  - **Green:** data loaded in the last 15 minutes.
  - **Red:** only when it really cannot connect, after about 30 seconds of trying.
- The colour comes from the real connection state, not hardcoded.
- A battery ring around the icon only when the battery is low or charging. The dot then sits inside the ring.

**Proposed**
- "Low" means under 20%. Exact percentage on the device page.
- With no band paired, show "Connect your band". Give the dot a VoiceOver label.

### 3.2 Data
**Decided**
- The band is the source of truth. Read everything it provides, including steps.
- Without the band, fall back to Apple Health.
- **Never mix or add the two sources.**

**Proposed**
- One source per day, labelled: the band if it has data that day, otherwise Apple Health. (A day with the band on the charger will read low.)

**State today**
- Read: heart rate, HRV, stress, sleep stages (`BandSync`).
- Not read: steps, calories and distance (`0x43`, every 15 min), SpO2 (hourly), live readings, battery (`0x03`).
- The app reads only walking distance from Apple Health, not steps.
- Frequencies and commands: `BAND_SPEC.md` section 1.

## 4. Stats

**Decided**
- Top to bottom:
  1. Period switch: week, month, three months.
  2. **Progress:** a row each for body, sleep, activity and food, with a trend line and arrow.
  3. **Patterns:** how the areas relate to each other (correlations).
  4. **Work on this:** the one area furthest from its goal, why, and one step.
  5. **Going well:** a short positive line.
  6. **Long term:** slow trends.
- A chat bar that is always visible while scrolling, with a short placeholder like "Ask about your stats". No separate card promoting it.
- An easy button to You → Goals.

**Proposed**
- Progress rows open that card's detail. Patterns shows two or three findings with a tiny chart each.
- Long term shows resting heart rate and sleep score.
- `Insights.focus` can pick "Work on this"; Stats does not use it today.

**Open**
- Which patterns to show, and what appears before there is enough data.

## 5. Goals and You

**Decided**
- Step goal: use the value from onboarding, no new flat number.
- You is a short list, each row opening its own page:
  1. **Goals:** a smooth slider for each goal (calories, steps, sleep, workouts).
  2. **About you:** goal type, weight, how active you are, sleep times, foods you don't eat.
  3. **Your activities**
  4. **Notifications**
  5. **Band**
  6. **Appearance**
  7. **AI and subscription**
  8. **Data and privacy**
- Protein, carbs and fat follow the calorie goal.
- Remove the "Home order" setting (`HomeOrderView`), since cards are reordered on Home.
- Weight is not added to the + button.

**Proposed**
- Onboarding works out a walking goal in km (`Plan.walkMeters`); convert it at about 1,400 steps per km, rounded to 500.

## 6. To do later
- **Coach screen:** opens from the hero. To be designed.
- **Onboarding goals:** make the last page ("Your plan is ready", `PlanReadyStep`) editable, with worked-out values filled in, a slider for each, and **steps per day** instead of km. You can change them or just continue.
- **Stats chat:** a text field above the bottom menu, as in the Claude or ChatGPT iPhone apps. Type or talk to an assistant with the context of all your data, with a very smooth transition. It sends health data to the AI, so it needs consent (`AIConsent.swift`) and an updated privacy text.

## 7. Choices for the first build
The go-ahead to build everything came on 2026-12-30: where something is **Proposed** or **Open**, take one approach and iterate later. This replaces "ask before building" at the top, and "Nothing here is implemented yet".

- Hero: three circles (Recovery, Activity, Food) and a short message. Tapping it opens the Coach, which is the same chat as on Stats.
- Recovery: "/ 100" with Low (<55), Fair (55–64), Good (65–79), Great (80+) and one line on what moved it. Tapping the Recovery circle shows the breakdown. The swipeable Recovery card goes.
- Light mode: Home has a white background and light grey cards, the top card included. One constant each, easy to change.
- Body card: verdict, today's chart, resting heart rate, HRV and stress.
- Data: one source per day. Food headline "950 kcal left".
- Patterns: sleep against next-day steps, calories and Recovery. Before there is enough data: "Still learning".
- Long term: resting heart rate and sleep score.
- Widgets are left as they are.
