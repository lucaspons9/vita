# Vita 1.0: App Store Connect fields

## Version page

**Promotional text**

Tell Vita what you ate, and let it read your walking distance and sleep. It shows you what to do next, from your next meal to your bedtime.

**Description**

```
Vita is a minimalist health companion that puts food, sleep and walking in one place and tells you what to do next.

TODAY AT A GLANCE
• A "Next up" card: what to eat, when to move, when to go to bed
• Calories and macros against your own plan
• Kilometers walked and sleep from Apple Health

ONE SCORE FOR YOUR DAY
The Vita Score (0 to 100) combines sleep, activity and food, and compares today with your week.

REMINDERS THAT ADAPT
Meal reminders disappear once you log the meal, the walking nudge only arrives when you're behind, and wind-down comes earlier after a short night.

SEE YOUR PROGRESS
Sleep, walking, workouts and food stats, weekly and monthly trends, and one thing to focus on this week.

BUSY PERIOD
Exams or a heavy week? Vita puts sleep first: earlier bedtime, lower walking goal, no calorie cut.

ALSO
• Home Screen and Lock Screen widgets
• Save your usual dishes
• Dark mode
• No account, no ads

APPLE HEALTH
With your permission, Vita reads your walking distance, sleep and workouts, and can save the meals you log as dietary energy.

AI FEATURES (optional)
Log meals by voice and get AI estimates of calories and macros, several meals at once. Turn them on with a subscription, or with your own OpenAI API key (OpenAI bills your account directly). Without them you can type meals and Vita matches them against its built-in food list.

The AI features subscription is a monthly auto-renewing subscription. Payment is charged to your Apple Account. It renews unless cancelled at least 24 hours before the end of the current period. Manage or cancel it in your App Store account settings.

Vita gives general wellness suggestions and nutrition estimates. It is not medical advice.

Terms of Use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy Policy: https://itsvita.netlify.app/privacy
```

**Keywords**

```
calorie,counter,macro,tracker,meal,voice,log,diet,protein,health,coach,workout,walking,habit
```

**Support URL:** https://itsvita.netlify.app/ (currently redirects to the privacy page, which has a contact email)

**Version:** 1.0

**Copyright:** 2026 followed by the legal name of the account owner

## App Review information

Sign-in required: **No**. Add your own name, phone and email as contact.

**Notes**

```
No account or login is needed. Complete the short onboarding to reach the app.
Apple Health access is optional; it is used for walking distance, sleep, workouts and saving dietary energy.
AI features (voice logging and AI calorie estimates) are unlocked by the subscription com.lucaspons.vita.pro.monthly or, alternatively, by the user's own OpenAI API key (You → AI features → Your own OpenAI key). The key is stored only in the device Keychain and the app then calls OpenAI directly with it (it never reaches our server); it is used for that user's own requests only and unlocks no other content. To see the paywall, finish onboarding and try to log a meal by voice.
Before any food text is sent to our server and OpenAI, the app asks for permission. It can be turned off in You.
Setting up your usual dishes by voice ("What do you usually eat?", in onboarding and in My dishes) is free: the screen says the recording goes to OpenAI and is not stored, and starting the recording is the user's choice (it can be skipped). Our server limits it per device.
Without AI features, meals can be typed and are matched against a built-in food list.
```

## Other pages

| Page | Field | Value |
|---|---|---|
| App Information | Subtitle | Calorie counter & daily coach |
| App Information | Categories | Health & Fitness, then Food & Drink |
| App Information | Content rights | No third-party content |
| App Information | Age rating | "None/No" except health or wellness topics: Yes |
| App Information | Regulated medical device | No |
| App Privacy | Privacy Policy URL | https://itsvita.netlify.app/privacy |
| App Privacy | Data collected | Audio Data (voice logs and dish set-up, not kept), Other User Content, Device ID, Purchase History: each "App Functionality", not linked, no tracking |
| Pricing and Availability | Price | Free |
| Pricing and Availability | Countries | All except China mainland |

## Subscription (Monetization → Subscriptions)

- Group: AI features (was Vita Pro; the name can be changed in App Store Connect, the product ID can't and stays)
- Product ID: `com.lucaspons.vita.pro.monthly`
- Duration: 1 month, €4.99
- Display name: AI features. Description: Unlimited AI food logging
- Review screenshot: the paywall
- Add it to version 1.0 before submitting (first subscription goes in with the app)
