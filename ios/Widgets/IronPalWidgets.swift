import WidgetKit
import SwiftUI
import ActivityKit
import AppIntents

@main
struct IronPalWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        WaterWidget()
        WorkoutLiveActivity()
        FastLiveActivity()
        WaterControl()
        StartWorkoutControl()
    }
}

// ---------------------------------------------------------------- timeline: today's snapshot from the app
struct SnapEntry: TimelineEntry {
    var date: Date
    var s: WidgetSnapshot
}

struct SnapProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapEntry { SnapEntry(date: Date(), s: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (SnapEntry) -> Void) { completion(SnapEntry(date: Date(), s: current())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86400))
        // refresh at midnight (new day resets) and at least every 2 hours
        let next = min(midnight, now.addingTimeInterval(2 * 3600))
        completion(Timeline(entries: [SnapEntry(date: now, s: current())], policy: .after(next)))
    }
    /// The app's snapshot; a new day starts from zero until the app writes again.
    private func current() -> WidgetSnapshot {
        guard var s = SharedBox.read() else { return .sample }
        if s.day != SharedBox.todayString() { s.kcal = 0; s.protein = 0; s.waterMl = 0; s.trainedToday = false }
        return s
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ironpal.today", provider: SnapProvider()) { e in
            TodayWidgetView(e: e).containerBackground(for: .widget) { WidgetPalette.bg }
                .widgetURL(URL(string: "ironpal://food"))
        }
        .configurationDisplayName("Today")
        .description("Calories and protein left, water, and today's workout.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var e: SnapEntry
    var body: some View {
        switch family {
        case .systemMedium: TodayMediumView(s: e.s)
        case .accessoryCircular: LockCircularView(s: e.s)
        case .accessoryRectangular: LockRectView(s: e.s)
        case .accessoryInline: Text(WText.line(e.s))
        default: TodaySmallView(s: e.s)
        }
    }
}

struct WaterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ironpal.water", provider: SnapProvider()) { e in
            WaterSmallView(s: e.s).containerBackground(for: .widget) { WidgetPalette.bg }
        }
        .configurationDisplayName("Water")
        .description("Tap to add a glass (250 ml).")
        .supportedFamilies([.systemSmall])
    }
}

// ---------------------------------------------------------------- Live Activities
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { ctx in
            WorkoutActivityView(title: ctx.attributes.workoutTitle, accentHex: ctx.attributes.accentHex, state: ctx.state)
                .activityBackgroundTint(WidgetPalette.bg.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let accent = Color(widgetHex: ctx.attributes.accentHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(ctx.state.restEnd != nil ? "Rest" : "Set", systemImage: "dumbbell.fill").font(.caption.bold()).foregroundStyle(accent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let s = ctx.state.restStart, let e = ctx.state.restEnd, e > s {
                        Text(timerInterval: s...e, countsDown: true).font(.title3.bold().monospacedDigit()).frame(width: 70).foregroundStyle(accent)
                    } else {
                        Text("\(ctx.state.doneSets)/\(ctx.state.totalSets)").font(.title3.bold().monospacedDigit())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.state.restEnd != nil ? (ctx.state.nextUp.map { "Next: \($0)" } ?? ctx.state.exercise) : ctx.state.exercise).font(.headline).lineLimit(1)
                        Text(ctx.state.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(accent)
            } compactTrailing: {
                if let s = ctx.state.restStart, let e = ctx.state.restEnd, e > s {
                    Text(timerInterval: s...e, countsDown: true).monospacedDigit().frame(width: 44).foregroundStyle(accent)
                } else {
                    Text("\(ctx.state.doneSets)/\(ctx.state.totalSets)").monospacedDigit()
                }
            } minimal: {
                Image(systemName: ctx.state.restEnd != nil ? "timer" : "dumbbell.fill").foregroundStyle(accent)
            }
        }
    }
}

struct FastLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FastActivityAttributes.self) { ctx in
            FastActivityView(start: ctx.attributes.start, end: ctx.state.end, accentHex: ctx.attributes.accentHex)
                .activityBackgroundTint(WidgetPalette.bg.opacity(0.85))
        } dynamicIsland: { ctx in
            let accent = Color(widgetHex: ctx.attributes.accentHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label("Fasting", systemImage: "moon.zzz.fill").font(.caption.bold()).foregroundStyle(accent) }
                DynamicIslandExpandedRegion(.trailing) { Text(timerInterval: ctx.attributes.start...ctx.state.end, countsDown: false).monospacedDigit().frame(width: 80) }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(timerInterval: ctx.attributes.start...ctx.state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(accent)
                }
            } compactLeading: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(accent)
            } compactTrailing: {
                Text(timerInterval: ctx.attributes.start...ctx.state.end, countsDown: false).monospacedDigit().frame(width: 52)
            } minimal: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(accent)
            }
        }
    }
}

// ---------------------------------------------------------------- Control Center / Lock Screen / Action button controls
struct WaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ironpal.control.water") {
            ControlWidgetButton(action: WaterButtonIntent()) { Label("Water +250 ml", systemImage: "drop.fill") }
        }
        .displayName("Log water")
        .description("Adds 250 ml to today in IronPal.")
    }
}

struct StartWorkoutControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ironpal.control.start") {
            ControlWidgetButton(action: StartWorkoutButtonIntent()) { Label("Start workout", systemImage: "figure.strengthtraining.traditional") }
        }
        .displayName("Start workout")
        .description("Opens IronPal and starts today's workout.")
    }
}
