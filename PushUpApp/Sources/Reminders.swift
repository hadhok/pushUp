import CoreLocation
import Foundation
import Observation
import PushUpCore
import UserNotifications

/// Un rappel : à heure fixe (certains jours) ou à l'arrivée / au départ d'un lieu.
struct Reminder: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case time, location }

    var id = UUID()
    var enabled = true
    var kind: Kind

    // Rappel à heure fixe
    /// Minutes depuis minuit.
    var minutes = 18 * 60
    /// Calendar.weekday (1 = dimanche … 7 = samedi) ; vide = tous les jours.
    var weekdays: [Int] = []
    var skipIfGoalReached = true

    // Rappel de lieu
    var placeName = ""
    var latitude = 0.0
    var longitude = 0.0
    var radius = 200.0
    var onArrival = true

    var coordinate: CLLocationCoordinate2D {
        get { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
        set {
            latitude = newValue.latitude
            longitude = newValue.longitude
        }
    }

    var hasLocation: Bool { latitude != 0 || longitude != 0 }

    var title: String {
        switch kind {
        case .time:
            let date = Calendar.app.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            return date.formatted(date: .omitted, time: .shortened)
        case .location:
            return placeName.isEmpty ? "Lieu" : placeName
        }
    }

    var subtitle: String {
        switch kind {
        case .time:
            return WeekdayFormatting.describe(weekdays)
        case .location:
            return (onArrival ? "En arrivant" : "En partant") + " · rayon \(Int(radius)) m"
        }
    }
}

enum WeekdayFormatting {
    /// Jours dans l'ordre de la semaine de l'utilisateur (Calendar.weekday).
    static var orderedWeekdays: [Int] {
        let first = Calendar.app.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    static func shortName(_ weekday: Int) -> String {
        Calendar.app.shortWeekdaySymbols[weekday - 1]
    }

    static func describe(_ weekdays: [Int]) -> String {
        let set = Set(weekdays)
        if set.isEmpty || set.count == 7 { return "Tous les jours" }
        if set == [2, 3, 4, 5, 6] { return "En semaine" }
        if set == [1, 7] { return "Le week-end" }
        return orderedWeekdays.filter(set.contains).map(shortName).joined(separator: ", ")
    }
}

/// Liste des rappels, enregistrée en JSON dans UserDefaults.
@MainActor
@Observable
final class ReminderStore {
    static let shared = ReminderStore()

    var reminders: [Reminder] {
        didSet { save() }
    }

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: SettingsKey.reminders),
           let decoded = try? JSONDecoder().decode([Reminder].self, from: data) {
            reminders = decoded
        } else if defaults.bool(forKey: SettingsKey.remindersEnabled) {
            // Reprise de l'ancien rappel unique.
            let minutes = defaults.object(forKey: SettingsKey.reminderMinutes) as? Int ?? Defaults.reminderMinutes
            reminders = [Reminder(kind: .time, minutes: minutes)]
        } else {
            reminders = []
        }
    }

    /// Relit les rappels enregistrés (après la restauration d'une sauvegarde).
    func reload() {
        let data = UserDefaults.standard.data(forKey: SettingsKey.reminders)
        reminders = data.flatMap { try? JSONDecoder().decode([Reminder].self, from: $0) } ?? []
    }

    private func save() {
        if let data = try? JSONEncoder().encode(reminders) {
            UserDefaults.standard.set(data, forKey: SettingsKey.reminders)
        }
    }

    func upsert(_ reminder: Reminder) {
        if let i = reminders.firstIndex(where: { $0.id == reminder.id }) {
            reminders[i] = reminder
        } else {
            reminders.append(reminder)
        }
    }
}

/// Programme les notifications locales de tous les rappels (§7.4).
/// Rappels à heure fixe : notifications ponctuelles sur les 10 prochains jours, pour pouvoir sauter
/// le jour où l'objectif est atteint. Rappels de lieu : déclenchés par iOS à l'entrée / la sortie de la zone.
enum ReminderScheduler {
    private static let daysAhead = 10
    /// iOS limite à 64 notifications en attente par app.
    private static let maxPending = 60

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    @MainActor
    static func refreshAll(todayTotal: Int) {
        let goal = UserDefaults.standard.object(forKey: SettingsKey.dailyGoal) as? Int ?? Defaults.dailyGoal
        schedule(
            reminders: ReminderStore.shared.reminders.filter(\.enabled),
            goal: goal,
            todayTotal: todayTotal,
            program: ProgramStore.shared.state
        )
    }

    private static func schedule(reminders: [Reminder], goal: Int, todayTotal: Int, program: ProgramState?) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let calendar = Calendar.autoupdatingCurrent
        let now = Date()
        let active = program.flatMap { $0.completed ? nil : $0 }
        let programDueToday = active.map { ProgramEngine.isSessionDue($0, now: now, calendar: calendar) } ?? false
        // Séance du programme déjà faite aujourd'hui : la journée compte comme faite.
        let programDoneToday = active?.lastSessionAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
        // Jour de la prochaine séance : seul ce jour-là annonce une séance du programme.
        let nextProgramDay = active.map { ProgramEngine.nextSessionDay($0, now: now, calendar: calendar) }
        var requests: [UNNotificationRequest] = []

        for reminder in reminders where reminder.kind == .time {
            let goalDone = todayTotal >= goal && !programDueToday
            let skipToday = reminder.skipIfGoalReached && (goalDone || programDoneToday)
            let dates = ReminderPlanner.occurrences(
                minutes: reminder.minutes, weekdays: reminder.weekdays, daysAhead: daysAhead,
                now: now, calendar: calendar, skipToday: skipToday
            )
            for date in dates {
                // Repos complet avant le test final : pas de rappel d'ici là.
                if let active, active.afterTaper, let nextProgramDay, calendar.startOfDay(for: date) < nextProgramDay { continue }
                let isProgramDay = nextProgramDay.map { calendar.isDate(date, inSameDayAs: $0) } ?? false
                let content = UNMutableNotificationContent()
                content.title = "PushUp"
                content.body = timeMessage(for: date, goal: goal, todayTotal: todayTotal,
                                           program: isProgramDay ? active : nil, calendar: calendar)
                content.sound = .default
                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                let id = "pushup.time.\(reminder.id.uuidString).\(Int(date.timeIntervalSince1970))"
                requests.append(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
        requests.sort { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture
            < ($1.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture }

        var locationRequests: [UNNotificationRequest] = []
        for reminder in reminders where reminder.kind == .location && reminder.hasLocation {
            let region = CLCircularRegion(center: reminder.coordinate, radius: reminder.radius, identifier: reminder.id.uuidString)
            region.notifyOnEntry = reminder.onArrival
            region.notifyOnExit = !reminder.onArrival
            let content = UNMutableNotificationContent()
            content.title = "PushUp"
            let place = reminder.placeName.isEmpty ? "ce lieu" : reminder.placeName
            content.body = reminder.onArrival
                ? "Vous voilà à \(place) : c'est le moment de faire quelques pompes 💪"
                : "Avant de quitter \(place), une petite série de pompes ? 💪"
            content.sound = .default
            let trigger = UNLocationNotificationTrigger(region: region, repeats: true)
            locationRequests.append(UNNotificationRequest(identifier: "pushup.place.\(reminder.id.uuidString)", content: content, trigger: trigger))
        }

        for request in locationRequests + requests.prefix(max(0, maxPending - locationRequests.count)) {
            center.add(request)
        }
    }

    private static func timeMessage(for date: Date, goal: Int, todayTotal: Int, program: ProgramState?, calendar: Calendar) -> String {
        let isToday = calendar.isDate(date, inSameDayAs: Date())
        // `program` n'est donné que pour le jour de la prochaine séance du programme.
        if let program {
            let plan = ProgramEngine.plannedSession(program)
            if program.afterTaper { return "Test final aujourd'hui : \(program.goalReps) pompes d'affilée. Vous êtes reposé, à vous ! 🏁" }
            if plan.isTest { return "Séance du programme : test du maximum aujourd'hui 💪" }
            if plan.isTaper { return "Séance du programme : séance légère, sans forcer, avant le test final 🍃" }
            return "Séance du programme aujourd'hui : niveau \(plan.level), jour \(plan.day) 💪"
        }
        if isToday && todayTotal > 0 && todayTotal < goal {
            let remaining = goal - todayTotal
            return "Il vous reste \(remaining) pompe\(remaining > 1 ? "s" : "") pour l'objectif du jour 💪"
        }
        return "C'est l'heure des pompes : objectif \(goal) aujourd'hui 💪"
    }
}

/// Autorisation de localisation et position actuelle (pour les rappels de lieu).
@MainActor
@Observable
final class LocationHelper: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var authorization: CLAuthorizationStatus
    var currentLocation: CLLocationCoordinate2D?
    /// Incrémenté à chaque nouvelle position (CLLocationCoordinate2D n'est pas Equatable).
    var locationUpdates = 0

    override init() {
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    func requestLocation() {
        if authorization == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.requestLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorization = status }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in
            self.currentLocation = coordinate
            self.locationUpdates += 1
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
