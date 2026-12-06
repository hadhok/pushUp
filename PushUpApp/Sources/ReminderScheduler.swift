import Foundation
import UserNotifications

/// Rappels quotidiens locaux (§7.4). On programme des notifications ponctuelles pour les 14 prochains jours
/// (au lieu d'une notification répétée) afin de pouvoir sauter le jour où l'objectif est déjà atteint.
/// Reprogrammé à chaque ouverture de l'app et après chaque séance.
enum ReminderScheduler {
    private static let prefix = "pushup.reminder."
    private static let daysAhead = 14

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func refresh(enabled: Bool, minutes: Int, goal: Int, todayTotal: Int) {
        let center = UNUserNotificationCenter.current()
        let ids = (0..<daysAhead).map { "\(prefix)\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard enabled else { return }

        let calendar = Calendar.autoupdatingCurrent
        let now = Date()
        let today = calendar.startOfDay(for: now)
        for offset in 0..<daysAhead {
            guard
                let day = calendar.date(byAdding: .day, value: offset, to: today),
                let fire = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                fire > now
            else { continue }

            let content = UNMutableNotificationContent()
            content.title = "PushUp"
            if offset == 0 {
                let remaining = goal - todayTotal
                if remaining <= 0 { continue }
                content.body = todayTotal == 0
                    ? "C'est l'heure des pompes : objectif \(goal) aujourd'hui 💪"
                    : "Il vous reste \(remaining) pompe\(remaining > 1 ? "s" : "") pour l'objectif du jour 💪"
            } else {
                content.body = "C'est l'heure des pompes : objectif \(goal) aujourd'hui 💪"
            }
            content.sound = .default

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            center.add(UNNotificationRequest(identifier: ids[offset], content: content, trigger: trigger))
        }
    }
}
