import XCTest

/// Walks through the app with demo data and saves a screenshot of each screen.
/// On the Simulator, files go to `$SIMULATOR_HOST_HOME/vita-screenshots` on the Mac (CI collects them from there);
/// they're also attached to the test result.
final class ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!
    private var count = 0

    override func setUp() {
        continueAfterFailure = true
    }

    private var folder: URL {
        let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] ?? NSTemporaryDirectory()
        let url = URL(fileURLWithPath: home).appendingPathComponent("vita-screenshots")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func shot(_ name: String) {
        sleep(1) // let animations settle
        count += 1
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: folder.appendingPathComponent(String(format: "%02d-%@.png", count, name)))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A time zone where it's between 5 and 6 PM right now, so the demo day has its meals, walking and workout.
    private var afternoon: [String: String] {
        let utcHour = Int(Date.now.timeIntervalSince1970 / 3600) % 24
        let ahead = 17 - utcHour > 14 ? 17 - utcHour - 24 : 17 - utcHour
        // These names count the other way round: Etc/GMT-5 is five hours ahead.
        return ["TZ": "Etc/GMT\(ahead > 0 ? "-" : "+")\(abs(ahead))"]
    }

    private func tab(_ label: String) {
        let inBar = app.tabBars.buttons[label]
        (inBar.exists ? inBar : app.buttons[label].firstMatch).tap()
    }

    /// Onboarding "Try it": the mic, then the meals that come back (`-voiceDemo`: sample meals).
    func testOnboardingDemo() { onboardingDemo(dark: false) }
    func testDarkOnboardingDemo() { onboardingDemo(dark: true) }

    private func onboardingDemo(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-reset", "-onboardingStep", "demo", "-voiceDemo"] + (dark ? ["-appearance", "dark"] : [])
        app.launch()
        let prefix = dark ? "dark-" : ""
        let start = app.buttons["Start talking"].firstMatch
        guard start.waitForExistence(timeout: 10) else { shot(prefix + "demo-missing"); return }
        shot(prefix + "onboarding-demo")
        start.tap()
        guard app.buttons["Save 3 meals"].firstMatch.waitForExistence(timeout: 10) else { shot(prefix + "demo-no-results"); return }
        shot(prefix + "onboarding-demo-results")
    }

    /// You → "Foods you don't eat" by voice (`-voiceDemo`: a sample list).
    func testAvoidFoodsVoice() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-voiceDemo"]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        tab("You")
        let about = app.buttons["about-you"].firstMatch
        if about.waitForExistence(timeout: 3) { about.tap() }
        let avoid = app.buttons["dictate-avoid"].firstMatch
        _ = avoid.waitForExistence(timeout: 2)
        for _ in 0..<6 where !(avoid.exists && avoid.isHittable) { app.swipeUp() }
        guard avoid.waitForExistence(timeout: 3) else { shot("avoid-missing"); return }
        avoid.tap()
        let start = app.buttons["Start talking"].firstMatch
        guard start.waitForExistence(timeout: 5) else { return }
        shot("avoid-ask")
        start.tap()
        let add = app.buttons["Add 4"].firstMatch
        guard add.waitForExistence(timeout: 8) else { shot("avoid-no-results"); return }
        shot("avoid-results")
        add.tap()
        sleep(1)
        app.swipeDown()
        shot("you-avoid")
    }

    /// You → Notifications.
    func testNotifications() {
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        tab("You")
        let row = app.buttons["notifications"].firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        guard row.waitForExistence(timeout: 3) else { shot("notifications-missing"); return }
        row.tap()
        shot("notifications")
        let add = app.buttons["add-reminder"].firstMatch
        for _ in 0..<3 where !(add.exists && add.isHittable) { app.swipeUp() }
        guard add.waitForExistence(timeout: 3) else { shot("add-reminder-missing"); return }
        add.tap()
        shot("add-reminder")
    }

    /// Every onboarding step, one launch each (`-onboardingStep`), for reviewing the whole flow at once.
    func testOnboardingAllSteps() {
        let steps = ["welcome", "sex", "birth", "height", "weight", "goal", "pace", "activity", "workoutGoal",
                     "sleep", "priority", "demo", "health", "building", "plan"]
        for (i, step) in steps.enumerated() {
            app = XCUIApplication()
            app.launchArguments = ["-reset", "-onboardingStep", step]
            app.launch()
            if step != "building" { sleep(1) }
            shot(String(format: "flow-%02d-%@", i + 1, step))
            app.terminate()
        }
    }

    func testOnboarding() {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        shot("onboarding")
    }

    func testWidgets() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-widgetGallery"]
        app.launch()
        shot("widgets")
        for i in 2...4 {
            app.swipeUp()
            shot("widgets-\(i)")
        }
    }

    /// The same screens with You → Appearance on Dark (`-appearance dark` doesn't change the saved setting).
    func testDarkMode() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-appearance", "dark"]
        app.launchEnvironment = afternoon
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        shot("dark-home")
        app.swipeUp()
        shot("dark-home-2")
        app.swipeDown()
        tab("Stats")
        shot("dark-trends")
        let months = app.buttons["Month"].firstMatch
        if months.waitForExistence(timeout: 3) {
            months.tap()
            shot("dark-trends-months")
            app.buttons["Week"].firstMatch.tap()
        }
        tab("You")
        shot("dark-you")
        app.swipeUp()
        shot("dark-you-2")
        app.swipeDown(); app.swipeDown()
        tab("Home")
        tab("Add")
        shot("dark-add")
        let food = app.buttons["Food"].firstMatch
        if food.waitForExistence(timeout: 3) {
            food.tap()
            shot("dark-food-log")
        }
    }

    /// Voice food logging as a Pro user (`-voiceDemo`: sample meals stand in for the mic and the server).
    func testVoiceLog() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-voiceDemo"]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        tab("Add")
        let food = app.buttons["Food"].firstMatch
        guard food.waitForExistence(timeout: 3) else { return }
        food.tap()
        let dictate = app.buttons["Dictate"].firstMatch
        if dictate.waitForExistence(timeout: 3) { dictate.tap() }
        let mic = app.buttons["Record what you ate"].firstMatch
        guard mic.waitForExistence(timeout: 5) else { shot("voice-missing-mic"); return }
        shot("voice-log")
        mic.tap()
        _ = app.staticTexts["3 meals"].firstMatch.waitForExistence(timeout: 10)
        shot("voice-results")
        app.swipeUp()
        shot("voice-results-2")
        app.swipeUp()
        shot("voice-results-3")
    }

    /// After "Don't allow": the food log opens for typing with the "AI estimates are off · Turn on" line, no popup.
    func testAIOff() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-voiceDemo", "-aiOff"]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        tab("Add")
        let food = app.buttons["Food"].firstMatch
        guard food.waitForExistence(timeout: 3) else { return }
        food.tap()
        let log = app.buttons["Dictate"].firstMatch
        if log.waitForExistence(timeout: 3) { log.tap() }
        _ = app.buttons["Turn on"].firstMatch.waitForExistence(timeout: 5)
        shot("ai-off-food-log")
    }

    /// Home with a found walk to save (`-detectedWalk`).
    func testFoundWalk() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-detectedWalk"]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        shot("home-found-walk")
        let modify = app.buttons["Modify"].firstMatch
        guard modify.waitForExistence(timeout: 3) else { return }
        modify.tap()
        let save = app.buttons["save-workout"].firstMatch
        guard save.waitForExistence(timeout: 3) else { shot("found-walk-sheet-missing"); return }
        shot("found-walk-modify")
        save.tap()
        shot("home-found-walk-saved")
    }

    func testDarkWidgets() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-widgetGallery", "-appearance", "dark"]
        app.launch()
        shot("dark-widgets")
        app.swipeUp()
        shot("dark-widgets-2")
    }

    func testDarkOnboarding() {
        app = XCUIApplication()
        app.launchArguments = ["-reset", "-appearance", "dark"]
        app.launch()
        shot("dark-onboarding")
    }

    func testMainScreens() {
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launchEnvironment = afternoon
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        shot("home")
        app.swipeUp()
        shot("home-2")
        app.swipeDown()
        // A past day of this week (future days are disabled; on a Monday there is none, so the shot is skipped).
        _ = app.buttons["day-0"].waitForExistence(timeout: 3)
        if let past = (0..<7).map({ app.buttons["day-\($0)"] }).first(where: { $0.exists && $0.isEnabled && !$0.isSelected }) {
            past.tap()
            shot("home-day")
            let back = app.buttons["Back to today"].firstMatch
            if back.waitForExistence(timeout: 3) { back.tap() }
        }
        let busy = app.buttons["Busy week"].firstMatch
        if busy.waitForExistence(timeout: 3) {
            busy.tap()
            sleep(1)
            shot("home-busy-week")
            let normal = app.staticTexts["Normal week"].firstMatch
            if normal.waitForExistence(timeout: 3) { normal.tap() } else { app.swipeDown() }
            sleep(1)
        }

        tab("Stats")
        shot("trends-weeks")
        app.swipeUp()
        shot("trends-weeks-2")
        app.swipeUp()
        shot("trends-weeks-3")
        app.swipeDown(); app.swipeDown()
        let months = app.buttons["Month"].firstMatch
        if months.waitForExistence(timeout: 3) {
            months.tap()
            shot("trends-months")
            app.swipeUp()
            shot("trends-months-2")
            app.swipeDown(); app.swipeDown()
            app.buttons["Week"].firstMatch.tap()
        }
        let sleepTrend = app.buttons["progress-sleep"].firstMatch
        if sleepTrend.waitForExistence(timeout: 3) {
            sleepTrend.tap()
            shot("trends-sleep-detail")
            app.navigationBars.buttons.firstMatch.tap()
        }
        let ask = app.textViews["ask-stats"].exists ? app.textViews["ask-stats"] : app.textFields["ask-stats"]
        if ask.waitForExistence(timeout: 3) {
            ask.tap()
            shot("coach")
            // Outside the bar, to put the keyboard away.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        }

        tab("You")
        shot("you")
        app.swipeUp()
        shot("you-2")
        app.swipeUp()
        shot("you-3")
        app.swipeDown()
        let goals = app.buttons["you-goals"].firstMatch
        for _ in 0..<3 where !goals.isHittable { app.swipeDown() }
        if goals.waitForExistence(timeout: 3) {
            goals.tap()
            shot("goals")
            app.navigationBars.buttons.firstMatch.tap()
        }
        // AI features: subscribe or use your own OpenAI key.
        let ai = app.buttons["you-ai"].firstMatch
        if ai.waitForExistence(timeout: 3) { ai.tap() }
        let subscribe = app.buttons["Subscribe"].firstMatch
        for _ in 0..<3 where !subscribe.isHittable { app.swipeUp() }
        if subscribe.waitForExistence(timeout: 3) {
            subscribe.tap()
            shot("ai-features")
            let ownKey = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Use your own OpenAI key")).firstMatch
            if ownKey.waitForExistence(timeout: 3) {
                ownKey.tap()
                shot("ai-own-key")
            }
            app.swipeDown(velocity: .fast)
            app.swipeDown(velocity: .fast)
        }

        tab("Home")
        for name in ["body", "sleep", "activity", "food"] {
            let detail = app.buttons["detail-\(name)"].firstMatch
            for _ in 0..<5 where !(detail.exists && detail.isHittable) { app.swipeUp() }
            guard detail.exists, detail.isHittable else { continue }
            detail.tap()
            shot("detail-\(name)")
            app.navigationBars.buttons.firstMatch.tap()
        }
        let recovery = app.buttons["hero-recovery"].firstMatch
        for _ in 0..<5 where !(recovery.exists && recovery.isHittable) { app.swipeDown() }
        if recovery.exists, recovery.isHittable {
            recovery.tap()
            let score = app.buttons["body-recovery"].firstMatch
            for _ in 0..<5 where !(score.exists && score.isHittable) { app.swipeUp() }
            if score.exists, score.isHittable {
                score.tap()
                shot("recovery")
                app.swipeDown(velocity: .fast)
            }
            app.navigationBars.buttons.firstMatch.tap()
        }

        tab("Add")
        shot("add")
        let food = app.buttons["Food"].firstMatch
        if food.waitForExistence(timeout: 3) {
            food.tap()
            shot("food-log")
        }
    }
}
