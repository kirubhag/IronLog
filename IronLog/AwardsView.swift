import SwiftUI

struct Award: Identifiable {
    let title: String
    let requirement: String
    let symbol: String
    let color: Color
    let value: Int
    let target: Int

    var id: String { title }
    var isUnlocked: Bool { value >= target }

    /// The first three are featured on Home.
    static func all(metrics: HealthMetrics, sessions: [WorkoutSession], weekStreak: Int) -> [Award] {
        [
            Award(title: "10K Step Streak", requirement: "7 Days", symbol: "flame.fill",
                  color: Color(hex: "#F5A623"), value: metrics.stepStreakDays, target: 7),
            Award(title: "Iron Master", requirement: "30 Workouts", symbol: "dumbbell.fill",
                  color: Color(hex: "#14B8A6"), value: sessions.count, target: 30),
            Award(title: "Daily Tri-Ring", requirement: "Full Activity", symbol: "star.fill",
                  color: Color(hex: "#00B4D8"), value: metrics.allRingsClosed ? 1 : 0, target: 1),
            Award(title: "First Rep", requirement: "1 Workout", symbol: "figure.strengthtraining.traditional",
                  color: Color(hex: "#30D158"), value: sessions.count, target: 1),
            Award(title: "Record Breaker", requirement: "Set a PR", symbol: "trophy.fill",
                  color: Color(hex: "#BF5AF2"), value: sessions.contains(where: \.hasPR) ? 1 : 0, target: 1),
            Award(title: "Consistency", requirement: "4 Week Streak", symbol: "calendar",
                  color: Color(hex: "#FF453A"), value: weekStreak, target: 4),
        ]
    }
}

struct AwardCard: View {
    @EnvironmentObject private var theme: ThemeManager
    let award: Award

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: award.isUnlocked ? award.symbol : "lock.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 66, height: 66)
                .background((award.isUnlocked ? award.color : Color.gray).gradient, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.55), lineWidth: 3).padding(5))
                .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(award.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.text)
                Text(award.isUnlocked || award.target == 1
                     ? award.requirement : "\(award.value)/\(award.target) · \(award.requirement)")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(width: 130)
        .background(award.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 20))
        .background(theme.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(theme.border))
        .accessibilityElement(children: .combine)
        .accessibilityValue(award.isUnlocked ? "Unlocked" : "Locked")
    }
}

struct AwardsSheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @Environment(\.dismiss) private var dismiss
    let awards: [Award]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: 12) {
                    ForEach(awards) { AwardCard(award: $0) }
                }
                .padding(16)
            }
            .background(theme.bg)
            .navigationTitle("All Awards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(theme.accent)
    }
}
