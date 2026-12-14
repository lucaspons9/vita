# Reply to App Review (Guideline 2.1, information needed)

Paste the block below into the App Store Connect reply AND into App Review Information → Notes.

```
1. SCREEN RECORDING
Link/attachment: <upload the recording to the reply and attach it>
Recorded on a physical iPhone on the latest iOS, starting from app launch. Shows: onboarding, Today screen, Apple Health permission, logging a meal by typing, the AI consent prompt, the Vita Pro paywall and subscription purchase (sandbox), voice logging, Stats, widgets, and the You tab settings (including "Start over", which erases all data on the device).
The app has no account, login or registration, so there is no account creation or account deletion flow. The app has no user-generated content shared with other users (all data stays on the device), so there is no reporting or blocking.

2. PURPOSE AND AUDIENCE
Vita is a minimalist health companion for adults who want to manage food, sleep and steps in one place. The problem: calorie and health apps need a lot of manual input and don't tell you what to do. Vita lets you log meals by voice or text, reads steps/sleep/workouts from Apple Health, gives a daily Vita Score (0-100), and a "Next up" card saying what to eat, when to move and when to go to bed. Reminders adapt to what you already did. A "busy period" mode prioritizes sleep. It gives general wellness suggestions and is not medical advice.

3. HOW TO ACCESS MAIN FEATURES
No login or sample files needed.
- Open the app and complete the short onboarding (sex, age, height, weight, goal, etc.). Apple Health access is optional; if you decline, steps/sleep show empty.
- Today tab: Next up card, calories/macros, steps and sleep rings, meals.
- Tap + to log a meal by typing (e.g. "2 eggs and toast"); matched against a built-in food list.
- Voice logging and AI estimates require Vita Pro (see 7). Tapping the mic shows the paywall; use a sandbox Apple account to subscribe.
- To test Vita Pro: finish onboarding, open Today, tap + then the mic (voice logging). The Vita Pro paywall appears; tap Subscribe and complete the purchase with your sandbox Apple Account (no real charge). After purchase, the mic works: say e.g. "two eggs and a coffee" and the AI estimate appears. The first time, the app asks permission before sending food text to our server/OpenAI. Cancel via You > Manage subscription.
- Before any food text is sent to our server/OpenAI, the app asks for permission (can be turned off in You).
- Stats tab: weekly/monthly sleep, walking, workouts and food trends.
- You tab: profile, My dishes, Display > Appearance, busy period, reminders, Data > Start over (erases everything).
Tip for testing without Health data: Health data may be empty on a new device; Today and Stats still work with logged meals.

4. EXTERNAL SERVICES
- Apple HealthKit: steps, sleep, workouts (read), dietary energy (write, optional).
- Apple StoreKit 2 / App Store: Vita Pro subscription and its verification.
- Apple on-device Speech Recognition: voice dictation (on device).
- Supabase (hosted backend, Edge Function "analyze-meal"): receives meal text, verifies the signed StoreKit transaction against Apple's root certificate, enforces a daily fair-use cap.
- OpenAI API: estimates calories and macros from the meal text (called only from our Supabase function; the API key is never in the app).
- WidgetKit / App Group for widgets; local notifications for reminders.
No analytics, no ads, no third-party tracking SDKs, no account system.

5. REGIONAL DIFFERENCES
None. The app functions the same in every region it is available in (all countries except mainland China). Only the subscription price is localized by Apple. Meal estimation works best for English text; the built-in food list is limited.

6. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. Vita is not a medical device and gives no diagnosis or treatment; it provides general wellness suggestions and nutrition estimates. It contains no protected third-party content.

7. IN-APP PURCHASE
One auto-renewing subscription: Vita Pro (com.lucaspons.vita.pro.monthly), €4.99/month. It unlocks voice meal logging and AI calorie/macro estimates (several meals at once, daily fair-use cap). Without it, the app is fully usable with typed logging and the built-in food list. The subscription is attached to this version, with a paywall review screenshot. Auto-renewal terms, Terms of Use (Apple standard EULA) and Privacy Policy are shown in the paywall and the App Store description.
```

## Before replying: checklist
- [ ] Record the screen on a real iPhone (Settings > Control Centre > Screen Recording, mic on for the voice part). Start from the home screen, tap the app icon. Keep it ~3-4 min.
- [ ] Confirm the subscription is "Ready to Submit" and attached to the version/build. A missing IAP is a common cause of this rejection.
- [ ] Say in the recording that "Start over" in You erases all data (there is no account to delete).
- [ ] Verify the 'Age rating' and screenshots show the actual app in use (2.3.3).
- [ ] Make sure the Supabase function is deployed and live (reviewers will hit it when testing Pro).
- [ ] Test the paywall in sandbox on a real device first.
