import CoreLocation
import MapKit
import PushUpCore
import SwiftData
import SwiftUI
import UserNotifications

/// Liste des rappels (§7.4) : à heure fixe ou selon un lieu.
struct RemindersView: View {
    @Environment(ReminderStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Query private var sessions: [WorkoutSession]

    @State private var editing: Reminder?
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined

    private var todayTotal: Int {
        let totals = PushUpStats.dailyTotals(sessions.map(\.statEntry), calendar: .app)
        return PushUpStats.total(on: Date(), totals, calendar: .app)
    }

    var body: some View {
        @Bindable var store = store
        List {
            if notificationStatus == .denied {
                Section {
                    Label("Les notifications sont désactivées pour PushUp. Activez-les dans Réglages › Notifications › PushUp.", systemImage: "bell.slash.fill")
                        .foregroundStyle(.red)
                    Button("Ouvrir les Réglages") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            }

            if store.reminders.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "bell.badge")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text("Aucun rappel")
                            .font(.headline)
                        Text("Ajoutez un rappel à heure fixe, ou quand vous arrivez chez vous, au bureau, à la salle…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                }
            } else {
                Section {
                    ForEach($store.reminders) { $reminder in
                        HStack {
                            Image(systemName: reminder.kind == .time ? "clock.fill" : "mappin.circle.fill")
                                .foregroundStyle(.orange)
                                .frame(width: 28)
                            Button {
                                editing = reminder
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(reminder.title)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(reminder.subtitle)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Toggle("Activé", isOn: $reminder.enabled)
                                .labelsHidden()
                        }
                    }
                    .onDelete { store.reminders.remove(atOffsets: $0) }
                } footer: {
                    Text("Les rappels à heure fixe sautent les jours où l'objectif est atteint (si l'option est cochée), sauf s'il reste une séance du programme. Les rappels de lieu se déclenchent à chaque passage.")
                }
            }
        }
        .navigationTitle("Rappels")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        editing = Reminder(kind: .time)
                    } label: {
                        Label("À une heure précise", systemImage: "clock")
                    }
                    Button {
                        editing = Reminder(kind: .location)
                    } label: {
                        Label("Dans un lieu", systemImage: "mappin.and.ellipse")
                    }
                } label: {
                    Label("Ajouter", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { reminder in
            NavigationStack {
                switch reminder.kind {
                case .time:
                    TimeReminderEditor(reminder: reminder, isNew: !store.reminders.contains { $0.id == reminder.id }, onSave: save)
                case .location:
                    LocationReminderEditor(reminder: reminder, isNew: !store.reminders.contains { $0.id == reminder.id }, onSave: save)
                }
            }
        }
        .task { await refreshStatus() }
        .onChange(of: store.reminders) { _, _ in
            Task {
                if store.reminders.contains(where: \.enabled), notificationStatus == .notDetermined {
                    _ = await ReminderScheduler.requestAuthorization()
                    await refreshStatus()
                }
                ReminderScheduler.refreshAll(todayTotal: todayTotal)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshStatus() } }
        }
    }

    private func save(_ reminder: Reminder) {
        store.upsert(reminder)
        editing = nil
    }

    private func refreshStatus() async {
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

// MARK: - Rappel à heure fixe

private struct TimeReminderEditor: View {
    @State var reminder: Reminder
    let isNew: Bool
    let onSave: (Reminder) -> Void
    @Environment(\.dismiss) private var dismiss

    private var time: Binding<Date> {
        Binding {
            Calendar.app.date(bySettingHour: reminder.minutes / 60, minute: reminder.minutes % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let c = Calendar.app.dateComponents([.hour, .minute], from: date)
            reminder.minutes = (c.hour ?? 18) * 60 + (c.minute ?? 0)
        }
    }

    /// Le sélecteur affiche tous les jours cochés quand la liste est vide (= tous les jours).
    private var days: Binding<[Int]> {
        Binding {
            reminder.weekdays.isEmpty ? Array(1...7) : reminder.weekdays
        } set: { newValue in
            reminder.weekdays = Set(newValue).count == 7 ? [] : newValue.sorted()
        }
    }

    var body: some View {
        Form {
            Section {
                DatePicker("Heure", selection: time, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
            }
            Section {
                WeekdayPicker(selection: days)
                HStack(spacing: 8) {
                    Button("Tous les jours") { reminder.weekdays = [] }
                    Button("En semaine") { reminder.weekdays = [2, 3, 4, 5, 6] }
                    Button("Week-end") { reminder.weekdays = [1, 7] }
                }
                .buttonStyle(.bordered)
                .font(.footnote)
            } header: {
                Text("Jours")
            } footer: {
                Text(WeekdayFormatting.describe(reminder.weekdays))
            }
            Section {
                Toggle("Pas de rappel si c'est déjà fait", isOn: $reminder.skipIfGoalReached)
            } footer: {
                Text("Pas de rappel le jour où l'objectif du jour est atteint ou la séance du programme faite.")
            }
        }
        .navigationTitle(isNew ? "Nouveau rappel" : "Rappel")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annuler") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Ajouter" : "Enregistrer") { onSave(reminder) }
                    .disabled(days.wrappedValue.isEmpty)
            }
        }
    }
}

// MARK: - Rappel de lieu

private struct LocationReminderEditor: View {
    @State var reminder: Reminder
    let isNew: Bool
    let onSave: (Reminder) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var location = LocationHelper()
    @State private var camera: MapCameraPosition = .automatic
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var waitingForPosition = false

    var body: some View {
        Form {
            Section {
                MapReader { proxy in
                    Map(position: $camera) {
                        if reminder.hasLocation {
                            Marker(reminder.placeName.isEmpty ? "Lieu" : reminder.placeName, coordinate: reminder.coordinate)
                                .tint(.orange)
                            MapCircle(center: reminder.coordinate, radius: reminder.radius)
                                .foregroundStyle(.orange.opacity(0.2))
                                .stroke(.orange, lineWidth: 2)
                        }
                        UserAnnotation()
                    }
                    .onTapGesture { point in
                        if let coordinate = proxy.convert(point, from: .local) {
                            reminder.coordinate = coordinate
                        }
                    }
                }
                .frame(height: 260)
                .listRowInsets(EdgeInsets())

                Button {
                    waitingForPosition = true
                    location.requestLocation()
                } label: {
                    Label("Utiliser ma position actuelle", systemImage: "location.fill")
                }
                if location.authorization == .denied || location.authorization == .restricted {
                    Text("La localisation est refusée pour PushUp : touchez la carte ou cherchez une adresse.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Touchez la carte pour placer le lieu.")
            }

            Section("Chercher une adresse") {
                HStack {
                    TextField("Adresse, lieu…", text: $query)
                        .textInputAutocapitalization(.never)
                        .onSubmit(search)
                        .submitLabel(.search)
                    if searching { ProgressView() }
                }
                ForEach(results, id: \.self) { item in
                    Button {
                        select(item)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(item.name ?? "Lieu")
                                .foregroundStyle(.primary)
                            if let address = item.placemark.title {
                                Text(address)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section {
                TextField("Nom (ex. Maison, Bureau, Salle)", text: $reminder.placeName)
                VStack(alignment: .leading) {
                    Text("Rayon : \(Int(reminder.radius)) m")
                    Slider(value: $reminder.radius, in: 100...1000, step: 50)
                }
                Picker("Déclencher", selection: $reminder.onArrival) {
                    Text("En arrivant").tag(true)
                    Text("En partant").tag(false)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("iOS déclenche le rappel à chaque entrée (ou sortie) de la zone, même si l'app est fermée. Un rayon d'au moins 200 m est plus fiable.")
            }
        }
        .navigationTitle(isNew ? "Rappel de lieu" : reminder.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annuler") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Ajouter" : "Enregistrer") { onSave(reminder) }
                    .disabled(!reminder.hasLocation)
            }
        }
        .onAppear {
            if reminder.hasLocation {
                camera = .region(MKCoordinateRegion(center: reminder.coordinate, latitudinalMeters: reminder.radius * 6, longitudinalMeters: reminder.radius * 6))
            } else {
                camera = .userLocation(fallback: .automatic)
                if location.authorization == .notDetermined { location.requestAuthorization() }
            }
        }
        .onChange(of: location.locationUpdates) { _, _ in
            guard waitingForPosition, let coordinate = location.currentLocation else { return }
            waitingForPosition = false
            reminder.coordinate = coordinate
            if reminder.placeName.isEmpty { reminder.placeName = "Ici" }
            recenter()
        }
        .onChange(of: reminder.radius) { _, _ in if reminder.hasLocation { recenter() } }
    }

    private func recenter() {
        withAnimation {
            camera = .region(MKCoordinateRegion(center: reminder.coordinate, latitudinalMeters: reminder.radius * 6, longitudinalMeters: reminder.radius * 6))
        }
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        searching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let current = location.currentLocation {
            request.region = MKCoordinateRegion(center: current, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        Task {
            let response = try? await MKLocalSearch(request: request).start()
            results = Array((response?.mapItems ?? []).prefix(6))
            searching = false
        }
    }

    private func select(_ item: MKMapItem) {
        reminder.coordinate = item.placemark.coordinate
        if reminder.placeName.isEmpty { reminder.placeName = item.name ?? "" }
        results = []
        query = ""
        recenter()
    }
}
