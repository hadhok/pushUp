import ActivityKit
import Foundation

/// Démarre, met à jour et termine la Live Activity de la séance.
@MainActor
final class LiveActivityController {
    private var activity: Activity<WorkoutActivityAttributes>?
    private var lastState: WorkoutActivityAttributes.ContentState?

    func start(title: String, modeLabel: String, startedAt: Date, state: WorkoutActivityAttributes.ContentState) {
        guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = WorkoutActivityAttributes(title: title, modeLabel: modeLabel, startedAt: startedAt)
        activity = try? Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: nil))
        lastState = state
    }

    /// N'envoie une mise à jour que si l'état a changé.
    func update(_ state: WorkoutActivityAttributes.ContentState) {
        guard let activity, state != lastState else { return }
        lastState = state
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }

    func end(_ state: WorkoutActivityAttributes.ContentState?) {
        guard let activity else { return }
        self.activity = nil
        var final = state ?? lastState
        final?.finished = true
        final?.restEnd = nil
        let content = final.map { ActivityContent(state: $0, staleDate: nil) }
        Task { await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(15 * 60))) }
    }
}
