import Foundation

/// Calcule les prochaines occurrences d'un rappel à heure fixe (§7.4).
public enum ReminderPlanner {
    /// Dates des rappels à `minutes` (depuis minuit) les jours `weekdays` (Calendar.weekday ; vide = tous les jours),
    /// sur les `daysAhead` prochains jours à partir d'aujourd'hui. Les heures déjà passées sont ignorées ;
    /// `skipToday` retire aussi celle d'aujourd'hui (objectif déjà atteint).
    public static func occurrences(
        minutes: Int, weekdays: [Int], daysAhead: Int, now: Date, calendar: Calendar, skipToday: Bool
    ) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<daysAhead).compactMap { offset in
            if offset == 0 && skipToday { return nil }
            guard
                let day = calendar.date(byAdding: .day, value: offset, to: today),
                weekdays.isEmpty || weekdays.contains(calendar.component(.weekday, from: day)),
                let fire = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                fire > now
            else { return nil }
            return fire
        }
    }
}
