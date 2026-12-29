import SwiftData
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var workout: WorkoutStore
    @EnvironmentObject private var toast: ToastCenter
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var healthSync = HealthSyncStatus.shared
    @StateObject private var health = HealthMetricsManager()
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \AttendanceEntry.dateKey, order: .reverse) private var attendance: [AttendanceEntry]
    @AppStorage("progressSection") private var progressSection = "calendar"
    @State private var showingAwards = false
    @State private var ringsVisible = false
    @State private var bellTaps = 0
    @Binding var tab: AppTab

    private var metrics: HealthMetrics { health.metrics }

    private var awards: [Award] {
        Award.all(metrics: metrics, sessions: sessions, weekStreak: Streak.weeks(in: attendance))
    }

    private struct RefreshKey: Equatable {
        let phase: ScenePhase, useHealth: Bool, syncing: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            navigationBar
            ScrollView {
                VStack(spacing: 16) {
                    greeting
                    ringsCard
                    stepsCard
                    logCard
                    awardsSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(theme.bg.ignoresSafeArea())
        .sheet(isPresented: $showingAwards) { AwardsSheet(awards: awards) }
        // Reloads again once a sync (which asks for Health permission) finishes.
        .task(id: RefreshKey(phase: scenePhase, useHealth: theme.healthKit, syncing: healthSync.isSyncing)) {
            guard scenePhase == .active else { return }
            await health.refresh(useHealth: theme.healthKit)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1).delay(0.15)) { ringsVisible = true }
        }
    }

    // MARK: Header

    private var navigationBar: some View {
        ZStack {
            Label("IronLog", systemImage: "dumbbell.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(theme.text)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                Button {
                    bellTaps += 1
                    Haptics.tap(theme.haptics)
                    toast.show("No new notifications")
                } label: {
                    Image(systemName: "bell")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(theme.text)
                        .symbolEffect(.bounce, value: bellTaps)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Notifications")
            }
        }
        .padding(.horizontal, 12)
    }

    private var greeting: some View {
        let hour = Calendar.current.component(.hour, from: .now)
        let (salutation, emoji) = switch hour {
        case 5..<12: ("Good morning", "☀️")
        case 12..<17: ("Good afternoon", "🌤️")
        default: ("Good evening", "🌙")
        }
        let name = auth.displayName.split(separator: " ").first.map(String.init) ?? "Athlete"
        let streak = Streak.days(in: attendance)

        return HStack(spacing: 10) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                Text("\(salutation), \(name) \(emoji)")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondary)
            }
            Spacer(minLength: 0)
            Text("🔥 \(streak) \(streak == 1 ? "day" : "days")")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.text)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.current.isDark ? Color.warning.opacity(0.18) : Color(hex: "#FFF7ED"), in: Capsule())
                .overlay(Capsule().stroke(theme.border))
                .accessibilityLabel("\(streak) day streak")
        }
    }

    private var avatar: some View {
        Group {
            if let image = auth.profileImage {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(auth.initials)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(theme.onAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.brandGradient)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    // MARK: Activity rings

    private static let moveColor = Color(hex: "#FF2D55")
    private static let exerciseColor = Color(hex: "#8CE600")
    private static let standColor = Color(hex: "#00C7E2")

    private var ringsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardTitle("Dynamic Activity Rings", showsSampleTag: true)
            ZStack {
                ring(metrics.moveProgress, Self.moveColor, lineWidth: 14).frame(width: 180, height: 180)
                ring(metrics.exerciseProgress, Self.exerciseColor, lineWidth: 14).frame(width: 145, height: 145)
                ring(metrics.standProgress, Self.standColor, lineWidth: 14).frame(width: 110, height: 110)
                VStack(spacing: 0) {
                    Text(metrics.dailyProgress, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 28, weight: .heavy))
                        .foregroundStyle(theme.text)
                    Text("Daily Goal")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 196)
            HStack(spacing: 8) {
                legend("Move/Calories", "\(Int(metrics.moveKcal))/\(Int(metrics.moveGoal)) kcal",
                       metrics.moveProgress, Self.moveColor)
                Spacer(minLength: 0)
                legend("Exercise/Workout", "\(Int(metrics.exerciseMinutes)) min",
                       metrics.exerciseProgress, Self.exerciseColor)
                Spacer(minLength: 0)
                legend("Stand", "\(Int(metrics.standHours)) hr", metrics.standProgress, Self.standColor)
            }
        }
        .dashboardCard()
    }

    private func ring(_ progress: Double, _ color: Color, lineWidth: CGFloat) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: ringsVisible ? progress : 0)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.8), value: progress)
        }
        .accessibilityHidden(true)
    }

    private func legend(_ title: String, _ value: String, _ progress: Double, _ color: Color) -> some View {
        HStack(spacing: 6) {
            ring(progress, color, lineWidth: 5).frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11)).foregroundStyle(theme.secondary)
                Text(value).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.text)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Steps

    private var stepsCard: some View {
        let green = Color(hex: "#30B158")
        let calories = "\(Int(metrics.moveKcal).formatted()) kcal burned"
        let detail = metrics.paces.map { "\(calories) • \($0.formatted()) paces" } ?? calories

        return VStack(alignment: .leading, spacing: 12) {
            cardTitle("Today's Steps", showsSampleTag: true)
            HStack(spacing: 12) {
                ZStack {
                    ring(metrics.stepProgress, green, lineWidth: 6)
                    Image(systemName: "figure.walk")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(metrics.steps.formatted())
                            .font(.system(size: 30, weight: .heavy))
                            .foregroundStyle(theme.text)
                        Text("steps").font(.system(size: 15)).foregroundStyle(theme.secondary)
                    }
                    HStack(spacing: 4) {
                        Text("Goal: \(metrics.stepGoal.formatted()) steps").foregroundStyle(theme.secondary)
                        if metrics.steps >= metrics.stepGoal {
                            Text("• Completed! 🎉").foregroundStyle(green)
                        }
                    }
                    .font(.system(size: 12))
                }
            }
            Divider().overlay(theme.border)
            VStack(alignment: .leading, spacing: 2) {
                Text("Step Distance: \(metrics.distanceKm.formatted(.number.precision(.fractionLength(1)))) km")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.text)
                Text(detail).font(.system(size: 12)).foregroundStyle(theme.secondary)
            }
        }
        .dashboardCard()
    }

    // MARK: Today's log

    private var logCard: some View {
        let todayKey = DateKey.string(from: .now)
        let session = sessions.first { DateKey.string(from: $0.date) == todayKey }
        let entry = attendance.first { $0.dateKey == todayKey }
        let summary: String
        if let session {
            let extra = [session.distanceText(theme.unit)].compactMap { $0 }
            summary = "\(session.title) completed (" + ([ "\(max(1, session.durationSeconds / 60))m" ] + extra).joined(separator: ", ") + ")"
        } else if let entry {
            summary = entry.status == .workout && !entry.note.isEmpty ? entry.note : entry.status.label
        } else {
            summary = "No workout logged yet"
        }
        let done = session != nil || entry?.status == .workout

        return Button(action: openLog) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Today's Log • Day \(dayNumber)")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.text)
                    HStack(spacing: 5) {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(done ? Color(hex: "#30D158") : theme.secondary)
                        Text(summary).foregroundStyle(theme.secondary).lineLimit(1)
                    }
                    .font(.system(size: 12))
                }
                Spacer(minLength: 0)
                weekStrip
            }
            .dashboardCard()
        }
        .buttonStyle(.plain)
        .accessibilityHint(workout.active == nil ? "Opens the calendar" : "Opens your workout")
    }

    /// Days since the first attendance mark, counting that day as 1.
    private var dayNumber: Int {
        guard let first = attendance.last.flatMap({ DateKey.date(from: $0.dateKey) }) else { return 1 }
        let calendar = DateKey.calendar
        let days = calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: .now)).day ?? 0
        return max(1, days + 1)
    }

    private var weekStrip: some View {
        let calendar = DateKey.calendar
        let start = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let workoutDays = Set(attendance.filter { $0.status == .workout }.map(\.dateKey))

        return HStack(spacing: 7) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { offset, letter in
                let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                let done = workoutDays.contains(DateKey.string(from: date))
                VStack(spacing: 6) {
                    Text(letter).font(.system(size: 11)).foregroundStyle(theme.secondary)
                    Circle()
                        .fill(done ? Color(hex: "#30D158") : theme.elevated)
                        .frame(width: 10, height: 10)
                }
                .frame(width: 11)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Workout days this week")
        .accessibilityValue("\(workoutDays.filter { $0 >= DateKey.string(from: start) }.count)")
    }

    private func openLog() {
        Haptics.tap(theme.haptics)
        if workout.active != nil {
            tab = .workout
        } else {
            progressSection = "calendar"
            tab = .progress
        }
    }

    // MARK: Awards

    private var awardsSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Recent Awards")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.text)
                Spacer()
                Button("See All →") { showingAwards = true }
                    .font(.system(size: 14))
                    .foregroundStyle(theme.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(awards.prefix(3)) { AwardCard(award: $0) }
                }
            }
        }
    }

    // MARK: Helpers

    private func cardTitle(_ title: String, showsSampleTag: Bool) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.text)
            Spacer()
            if showsSampleTag && health.isSample {
                Text("Sample data")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.secondary)
            }
        }
    }
}

private struct DashboardCard: ViewModifier {
    @EnvironmentObject private var theme: ThemeManager

    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(theme.border))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }
}

private extension View {
    func dashboardCard() -> some View { modifier(DashboardCard()) }
}

#Preview {
    HomeView(tab: .constant(.home))
        .environmentObject(ThemeManager())
        .environmentObject(AuthManager())
        .environmentObject(WorkoutStore())
        .environmentObject(ToastCenter())
        .modelContainer(for: [WorkoutSession.self, AttendanceEntry.self], inMemory: true)
}
