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
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        let meal = (content.userInfo["meal"] as? String).flatMap(MealType.init(rawValue:))
        switch response.actionIdentifier {
        case NotificationManager.Action.snoozeHour:
            NotificationManager.snooze(content, minutes: 60)
        case NotificationManager.Action.snooze15:
            NotificationManager.snooze(content, minutes: 15)
        case NotificationManager.Action.skipMeal:
            if let meal { await AppState.shared.skip(meal) }
        case NotificationManager.Action.logVoice:
            await AppState.shared.openVoiceLog(meal)
        case UNNotificationDefaultActionIdentifier where content.categoryIdentifier == NotificationManager.Category.meal:
            await AppState.shared.openVoiceLog(meal)
        default:
            break
        }
    }
}
