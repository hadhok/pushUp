import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PushUpWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
        TodayWidget()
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

// MARK: - Widget « Aujourd'hui » : objectif du jour et flamme de série

private let widgetOrange = Color(red: 0xF9 / 255, green: 0x73 / 255, blue: 0x16 / 255)
private let widgetDeepOrange = Color(red: 0xC2 / 255, green: 0x41 / 255, blue: 0x0C / 255)

struct TodayEntry: TimelineEntry {
    let date: Date
    /// nil : l'app n'a encore rien partagé (ou pas de groupe d'apps).
    let snapshot: WidgetSnapshot?
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: Date(), snapshot: WidgetSnapshot(day: Date(), todayTotal: 30, goal: 50, streak: 12, jokers: 1))
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : TodayEntry(date: Date(), snapshot: WidgetSnapshot.load()?.seen(on: Date())))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        let snapshot = WidgetSnapshot.load()
        let entries = [
            TodayEntry(date: now, snapshot: snapshot?.seen(on: now)),
            // À minuit : compteur à zéro.
            TodayEntry(date: midnight, snapshot: snapshot?.seen(on: midnight)),
        ]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Aujourd'hui")
        .description("Objectif du jour et série de jours.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

/// Flamme fixe (pas d'animation dans un widget).
private struct WidgetFlame: View {
    let streak: Int
    var height: CGFloat = 16

    var body: some View {
        ZStack {
            if streak > 0 {
                FlameShapes.outer.fill(streak >= 30 ? widgetDeepOrange : widgetOrange)
                if streak >= 3 { FlameShapes.inner.fill(Color.flameAmber) }
            } else {
                FlameShapes.outer.stroke(Color.secondary, lineWidth: 1.5)
            }
        }
        .frame(width: height * 0.8, height: height)
    }
}

private struct WidgetRing: View {
    let snapshot: WidgetSnapshot
    var lineWidth: CGFloat = 9

    var body: some View {
        let progress = min(1, Double(snapshot.todayTotal) / Double(max(snapshot.goal, 1)))
        ZStack {
            Circle().stroke(widgetOrange.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(widgetOrange, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                if snapshot.todayDone { WidgetFlame(streak: max(snapshot.streak, 1), height: 18) }
                Text("\(snapshot.todayTotal)")
                    .font(.system(size: snapshot.todayDone ? 18 : 24, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                Text("sur \(snapshot.goal)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct TodayWidgetView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(min(s.todayTotal, s.goal)), in: 0...Double(max(s.goal, 1))) {
                    Image(systemName: "flame.fill")
                } currentValueLabel: {
                    Text("\(s.todayTotal)")
                }
                .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text("PushUp").font(.headline)
                    Text(s.todayDone ? "Objectif atteint" : "\(s.todayTotal) / \(s.goal) pompes")
                    Label("\(s.streak) jour\(s.streak > 1 ? "s" : "")", systemImage: "flame.fill")
                }
            case .systemMedium:
                HStack(spacing: 16) {
                    WidgetRing(snapshot: s, lineWidth: 11)
                        .frame(width: 104, height: 104)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title(s))
                            .font(.headline)
                        streakLabel(s)
                        if s.jokers > 0 {
                            Label("\(s.jokers) joker\(s.jokers > 1 ? "s" : "")", systemImage: "shield.fill")
                                .font(.caption.bold())
                                .foregroundStyle(widgetDeepOrange)
                        }
                    }
                    Spacer(minLength: 0)
                }
            default:
                VStack(spacing: 8) {
                    streakLabel(s)
                    WidgetRing(snapshot: s)
                }
            }
        } else {
            VStack(spacing: 6) {
                WidgetFlame(streak: 0, height: 22)
                Text("Ouvrez PushUp pour voir votre objectif")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func title(_ s: WidgetSnapshot) -> String {
        if s.todayDone { return "Objectif atteint !" }
        let left = s.goal - s.todayTotal
        return "Encore \(left) pompe\(left > 1 ? "s" : "")"
    }

    private func streakLabel(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 4) {
            WidgetFlame(streak: s.streak, height: 15)
            Text("\(s.streak) jour\(s.streak > 1 ? "s" : "")")
                .font(.subheadline.bold())
        }
    }
}
