import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PushUpWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
    }
}

/// Séance en cours : écran verrouillé et Dynamic Island.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.orange)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("PushUp", systemImage: "figure.strengthtraining.functional")
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                        Text(context.attributes.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let setNumber = state.setNumber, let setCount = state.setCount {
                        Text("Série \(setNumber)/\(setCount)")
                            .font(.caption.bold())
                    } else {
                        Text(context.attributes.startedAt, style: .timer)
                            .font(.caption.monospacedDigit())
                            .multilineTextAlignment(.trailing)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    if let restEnd = state.restEnd, restEnd > Date(), !state.finished {
                        VStack(spacing: 0) {
                            Text("Repos")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(timerInterval: Date()...restEnd, countsDown: true)
                                .font(.system(size: 40, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .multilineTextAlignment(.center)
                        }
                    } else {
                        Text("\(state.count)")
                            .font(.system(size: 48, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    BottomLine(state: state)
                        .font(.caption)
                }
            } compactLeading: {
                Image(systemName: state.restEnd != nil ? "timer" : "figure.strengthtraining.functional")
                    .foregroundStyle(.orange)
            } compactTrailing: {
                if let restEnd = state.restEnd, restEnd > Date(), !state.finished {
                    Text(timerInterval: Date()...restEnd, countsDown: true)
                        .monospacedDigit()
                        .frame(maxWidth: 44)
                } else {
                    Text("\(state.count)")
                        .monospacedDigit()
                        .bold()
                }
            } minimal: {
                Text("\(state.count)")
                    .monospacedDigit()
                    .bold()
                    .foregroundStyle(.orange)
            }
            .keylineTint(.orange)
        }
    }
}

private struct BottomLine: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        if state.finished {
            Text("Séance terminée : \(state.total) pompes 💪")
        } else if let target = state.setTarget {
            Text(state.setIsMax ? "Objectif : au moins \(target), puis le maximum" : "Objectif de la série : \(target)")
                .foregroundStyle(state.count >= target ? .green : .secondary)
        } else {
            Text("Total : \(state.total) pompes")
                .foregroundStyle(.secondary)
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        let state = context.state
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label(context.attributes.title, systemImage: "figure.strengthtraining.functional")
                    .font(.subheadline.bold())
                    .foregroundStyle(.orange)
                Text(context.attributes.modeLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                BottomLine(state: state)
                    .font(.caption)
                if let restEnd = state.restEnd, restEnd > Date(), !state.finished {
                    ProgressView(timerInterval: Date()...restEnd, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .tint(.orange)
                }
            }
            Spacer()
            VStack(spacing: 0) {
                if let restEnd = state.restEnd, restEnd > Date(), !state.finished {
                    Text("Repos")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(timerInterval: Date()...restEnd, countsDown: true)
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 110, alignment: .trailing)
                } else {
                    Text("\(state.count)")
                        .font(.system(size: 52, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                    if let setNumber = state.setNumber, let setCount = state.setCount, !state.finished {
                        Text("série \(setNumber)/\(setCount)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding()
    }
}
