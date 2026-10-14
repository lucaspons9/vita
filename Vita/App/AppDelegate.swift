import UIKit
import UserNotifications

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationManager.registerCategories()
        AppState.shared.startBackgroundUpdates()
        if ProcessInfo.processInfo.arguments.contains("-nudgeTest") {
            Task { await NotificationManager.sendTest() }
        }
        return true
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    // Completion-handler form: UIKit requires the handler on the main thread, which the async form doesn't guarantee.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        let action = response.actionIdentifier
        Task { @MainActor in
            let meal = (content.userInfo["meal"] as? String).flatMap(MealType.init(rawValue:))
            switch action {
            case NotificationManager.Action.snoozeHour:
                NotificationManager.snooze(content, minutes: 60)
            case NotificationManager.Action.snooze15:
                NotificationManager.snooze(content, minutes: 15)
            case NotificationManager.Action.skipMeal:
                if let meal { AppState.shared.skip(meal) }
            case NotificationManager.Action.logVoice:
                AppState.shared.openVoiceLog(meal)
            case UNNotificationDefaultActionIdentifier where content.categoryIdentifier == NotificationManager.Category.meal:
                AppState.shared.openVoiceLog(meal)
            case NotificationManager.Action.logWorkout,
                 UNNotificationDefaultActionIdentifier where content.categoryIdentifier == NotificationManager.Category.workout:
                AppState.shared.openWorkoutLog()
            default:
                break
            }
            completionHandler()
        }
    }
}
