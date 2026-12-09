import SwiftData
import SwiftUI

/// Ajout manuel d'une séance (§5.8) : nombre de pompes et date.
struct ManualEntryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var count = 10
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre de pompes") {
                    HStack {
                        TextField("Pompes", value: $count, format: .number)
                            .keyboardType(.numberPad)
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Stepper("", value: $count, in: 1...1000)
                            .labelsHidden()
                    }
                    HStack {
                        ForEach([5, 10, 20, 50], id: \.self) { n in
                            Button("+\(n)") { count = min(1000, count + n) }
                                .buttonStyle(.bordered)
                        }
                    }
                }
                Section {
                    DatePicker("Date", selection: $date, in: ...Date())
                }
            }
            .navigationTitle("Ajouter des pompes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        context.insert(WorkoutSession(startedAt: date, duration: 0, count: count, source: .manual))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(count < 1 || count > 1000)
                }
            }
        }
    }
}
