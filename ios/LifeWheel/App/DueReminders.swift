import Foundation
import LifeWheelCore
import UserNotifications

/// The notifications for fading and practice areas (`Area.reminders`): a while before one is due,
/// when it is due, and a while after. They are local notifications, laid out afresh from the areas
/// every time the data loads, since each "Did it" moves the due date.
@MainActor
enum DueReminders {
    /// The lengths offered for "before" and "after", in minutes.
    static let choices = [15, 30, 60, 120, 180, 360, 720, 1440, 2880, 4320, 10080]

    /// "15 minutes", "3 hours", "1 day", "1 week".
    static func length(_ minutes: Int) -> String {
        func plural(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
        switch minutes {
        case 10080... where minutes % 10080 == 0: return plural(minutes / 10080, "week")
        case 1440... where minutes % 1440 == 0: return plural(minutes / 1440, "day")
        case 60... where minutes % 60 == 0: return plural(minutes / 60, "hour")
        default: return plural(minutes, "minute")
        }
    }

    static func nearest(_ minutes: Int) -> Int {
        choices.min { abs($0 - minutes) < abs($1 - minutes) } ?? 1440
    }

    /// Asks for permission the first time; false when notifications are not allowed.
    static func authorize() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// True when the person has turned notifications off for the app.
    static func denied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    private static let prefix = "due-"
    /// iOS keeps at most 64 pending notifications per app.
    private static let most = 60
    private static let banner = Banner()
    private static var running: Task<Void, Never>?

    /// Replaces every pending reminder with the ones `areas` call for from `now` on.
    static func schedule(for areas: [Area], now: Date = Date()) {
        guard !AppConfig.demoRequested, !AppConfig.isPreview else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = banner

        var wanted: [(date: Date, request: UNNotificationRequest)] = []
        for area in areas where area.kind.isRepeating && area.reminders.isOn && !area.archived {
            guard let due = Fading.due(area) else { continue }
            for m in area.reminders.moments(due: due) where m.date > now {
                let content = UNMutableNotificationContent()
                content.title = area.name
                switch m.moment {
                case .before: content.body = "Due in \(length(area.reminders.beforeMinutes))."
                case .due: content.body = area.kind == .practice ? "Time to practise: it's due now." : "It's due now."
                case .after: content.body = "\(length(area.reminders.afterMinutes).capitalizedFirst) overdue."
                }
                content.sound = .default
                content.threadIdentifier = area.id
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: m.date)
                wanted.append((m.date, UNNotificationRequest(
                    identifier: "\(prefix)\(area.id)-\(m.moment.rawValue)", content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))))
            }
        }
        let requests = wanted.sorted { $0.date < $1.date }.prefix(most).map(\.request)

        // One at a time, so a quick second load cannot interleave with the first.
        let previous = running
        running = Task {
            await previous?.value
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for r in requests { try? await center.add(r) }
        }
    }

    /// Shows a reminder as a banner while the app is open too.
    private final class Banner: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(_ center: UNUserNotificationCenter,
                                    willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
            [.banner, .sound]
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
