import Combine
import Foundation

struct HealthMetrics {
    var moveKcal = 0.0
    var moveGoal = 800.0
    var exerciseMinutes = 0.0
    var exerciseGoal = 60.0
    var standHours = 0.0
    var standGoal = 12.0
    var steps = 0
    var stepGoal = 10_000
    var distanceKm = 0.0
    /// Health has no equivalent, so only sample data provides it.
    var paces: Int?
    /// Consecutive days, up to 7, that reached the step goal.
    var stepStreakDays = 0

    var moveProgress: Double { Self.ratio(moveKcal, moveGoal) }
    var exerciseProgress: Double { Self.ratio(exerciseMinutes, exerciseGoal) }
    var standProgress: Double { Self.ratio(standHours, standGoal) }
    var stepProgress: Double { Self.ratio(Double(steps), Double(stepGoal)) }
    /// Average of the three rings, each capped at its goal.
    var dailyProgress: Double { (moveProgress + exerciseProgress + standProgress) / 3 }
    var allRingsClosed: Bool { moveProgress >= 1 && exerciseProgress >= 1 && standProgress >= 1 }

    private static func ratio(_ value: Double, _ goal: Double) -> Double {
        goal > 0 ? min(1, value / goal) : 0
    }

    static let sample = HealthMetrics(
        moveKcal: 640, exerciseMinutes: 42, standHours: 9,
        steps: 10_428, distanceKm: 7.8, paces: 11_200, stepStreakDays: 7
    )
}

/// Feeds the Home dashboard: Apple Health when sync is on, sample values otherwise.
final class HealthMetricsManager: ObservableObject {
    @Published private(set) var metrics = HealthMetrics.sample
    @Published private(set) var isSample = true

    func refresh(useHealth: Bool) async {
        guard useHealth, HealthKitManager.isAvailable else {
            metrics = .sample
            isSample = true
            return
        }
        // Don't leave sample numbers on screen while Health is being read.
        if isSample {
            metrics = HealthMetrics()
            isSample = false
        }
        metrics = await HealthKitManager.todayMetrics()
    }
}
