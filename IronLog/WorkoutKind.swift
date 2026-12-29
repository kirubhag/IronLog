import HealthKit
import SwiftUI

enum WorkoutCategory: String, CaseIterable, Identifiable {
    case strength, cardio, hiit, mindBody, sports, dance, other

    var id: String { rawValue }

    var name: String {
        switch self {
        case .strength: "Strength"
        case .cardio: "Cardio"
        case .hiit: "HIIT & Conditioning"
        case .mindBody: "Mind & Body"
        case .sports: "Sports"
        case .dance: "Dance"
        case .other: "Other"
        }
    }

    var colorHex: String {
        switch self {
        case .strength: "#FF9F0A"
        case .cardio: "#FF453A"
        case .hiit: "#8E5CF0"
        case .mindBody: "#1FA6A0"
        case .sports: "#3478F6"
        case .dance: "#F0509B"
        case .other: "#8E8E93"
        }
    }

    var color: Color { Color(hex: colorHex) }

    var symbol: String {
        switch self {
        case .strength: "dumbbell.fill"
        case .cardio: "figure.run"
        case .hiit: "timer"
        case .mindBody: "figure.mind.and.body"
        case .sports: "sportscourt.fill"
        case .dance: "figure.dance"
        case .other: "figure.mixed.cardio"
        }
    }

    var kinds: [WorkoutKind] { WorkoutKind.allCases.filter { $0.category == self } }
}

/// A workout IronLog can record, with the Apple Health activity it maps to.
enum WorkoutKind: String, CaseIterable, Identifiable, Codable {
    case strength, functionalStrength, core
    case indoorRun, outdoorRun, indoorWalk, outdoorWalk, hiking, indoorCycle, outdoorCycle
    case elliptical, stairClimber, rowing, swimming
    case hiit, crossTraining, jumpRope, boxing, kickboxing
    case yoga, pilates, taiChi, flexibility, cooldown
    case soccer, basketball, tennis, badminton, cricket, golf
    case cardioDance, socialDance
    case other

    var id: String { rawValue }

    var name: String {
        switch self {
        case .strength: "Strength Training"
        case .functionalStrength: "Functional Strength"
        case .core: "Core Training"
        case .indoorRun: "Indoor Run"
        case .outdoorRun: "Outdoor Run"
        case .indoorWalk: "Indoor Walk"
        case .outdoorWalk: "Outdoor Walk"
        case .hiking: "Hiking"
        case .indoorCycle: "Indoor Cycle"
        case .outdoorCycle: "Outdoor Cycle"
        case .elliptical: "Elliptical"
        case .stairClimber: "Stair Climber"
        case .rowing: "Rowing"
        case .swimming: "Pool Swim"
        case .hiit: "HIIT"
        case .crossTraining: "Cross Training"
        case .jumpRope: "Jump Rope"
        case .boxing: "Boxing"
        case .kickboxing: "Kickboxing"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .taiChi: "Tai Chi"
        case .flexibility: "Flexibility"
        case .cooldown: "Cooldown"
        case .soccer: "Soccer"
        case .basketball: "Basketball"
        case .tennis: "Tennis"
        case .badminton: "Badminton"
        case .cricket: "Cricket"
        case .golf: "Golf"
        case .cardioDance: "Cardio Dance"
        case .socialDance: "Social Dance"
        case .other: "Other Workout"
        }
    }

    var category: WorkoutCategory {
        switch self {
        case .strength, .functionalStrength, .core: .strength
        case .indoorRun, .outdoorRun, .indoorWalk, .outdoorWalk, .hiking, .indoorCycle, .outdoorCycle,
             .elliptical, .stairClimber, .rowing, .swimming: .cardio
        case .hiit, .crossTraining, .jumpRope, .boxing, .kickboxing: .hiit
        case .yoga, .pilates, .taiChi, .flexibility, .cooldown: .mindBody
        case .soccer, .basketball, .tennis, .badminton, .cricket, .golf: .sports
        case .cardioDance, .socialDance: .dance
        case .other: .other
        }
    }

    var symbol: String {
        switch self {
        case .strength, .functionalStrength: "dumbbell.fill"
        case .core: "figure.core.training"
        case .indoorRun, .outdoorRun: "figure.run"
        case .indoorWalk, .outdoorWalk: "figure.walk"
        case .hiking: "figure.hiking"
        case .indoorCycle, .outdoorCycle: "figure.outdoor.cycle"
        case .elliptical: "figure.elliptical"
        case .stairClimber: "figure.stair.stepper"
        case .rowing: "figure.rower"
        case .swimming: "figure.pool.swim"
        case .hiit: "timer"
        case .crossTraining: "figure.cross.training"
        case .jumpRope: "figure.jumprope"
        case .boxing: "figure.boxing"
        case .kickboxing: "figure.kickboxing"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .taiChi: "figure.mind.and.body"
        case .flexibility: "figure.flexibility"
        case .cooldown: "figure.cooldown"
        case .soccer: "soccerball"
        case .basketball: "basketball.fill"
        case .tennis: "tennis.racket"
        case .badminton: "figure.badminton"
        case .cricket: "figure.cricket"
        case .golf: "figure.golf"
        case .cardioDance, .socialDance: "figure.dance"
        case .other: "figure.mixed.cardio"
        }
    }

    var isStrength: Bool { category == .strength }

    // MARK: Apple Health

    var activityType: HKWorkoutActivityType {
        switch self {
        case .strength: .traditionalStrengthTraining
        case .functionalStrength: .functionalStrengthTraining
        case .core: .coreTraining
        case .indoorRun, .outdoorRun: .running
        case .indoorWalk, .outdoorWalk: .walking
        case .hiking: .hiking
        case .indoorCycle, .outdoorCycle: .cycling
        case .elliptical: .elliptical
        case .stairClimber: .stairClimbing
        case .rowing: .rowing
        case .swimming: .swimming
        case .hiit: .highIntensityIntervalTraining
        case .crossTraining: .crossTraining
        case .jumpRope: .jumpRope
        case .boxing: .boxing
        case .kickboxing: .kickboxing
        case .yoga: .yoga
        case .pilates: .pilates
        case .taiChi: .taiChi
        case .flexibility: .flexibility
        case .cooldown: .cooldown
        case .soccer: .soccer
        case .basketball: .basketball
        case .tennis: .tennis
        case .badminton: .badminton
        case .cricket: .cricket
        case .golf: .golf
        case .cardioDance: .cardioDance
        case .socialDance: .socialDance
        case .other: .other
        }
    }

    var isIndoor: Bool {
        switch self {
        case .outdoorRun, .outdoorWalk, .hiking, .outdoorCycle,
             .soccer, .basketball, .tennis, .cricket, .golf: false
        default: true
        }
    }

    /// The Health quantity that holds this workout's distance, if it has one.
    var distanceType: HKQuantityType? {
        switch self {
        case .indoorRun, .outdoorRun, .indoorWalk, .outdoorWalk, .hiking: HKQuantityType(.distanceWalkingRunning)
        case .indoorCycle, .outdoorCycle: HKQuantityType(.distanceCycling)
        case .swimming: HKQuantityType(.distanceSwimming)
        default: nil
        }
    }

    var tracksDistance: Bool { distanceType != nil }

    /// Picks the kind for a workout read from Health. Unknown activities become `.other`.
    init(activity: HKWorkoutActivityType, indoor: Bool?) {
        let matches = Self.allCases.filter { $0.activityType == activity && $0 != .other }
        if let indoor, let exact = matches.first(where: { $0.isIndoor == indoor }) {
            self = exact
        } else {
            // Health doesn't always say; running, walking and cycling are mostly outdoors.
            self = matches.first(where: { !$0.isIndoor }) ?? matches.first ?? .other
        }
    }

    // MARK: Calories

    /// Typical metabolic equivalent. Strength training is about 5.
    private var defaultMET: Double {
        switch self {
        case .strength, .functionalStrength, .elliptical: 5
        case .core: 3.8
        case .indoorRun: 8.3
        case .outdoorRun: 9.8
        case .indoorWalk, .outdoorWalk: 3.5
        case .hiking: 6
        case .indoorCycle: 7
        case .outdoorCycle: 7.5
        case .stairClimber: 8.8
        case .rowing: 7
        case .swimming: 6
        case .hiit, .crossTraining: 8
        case .jumpRope: 11
        case .boxing: 7.8
        case .kickboxing: 10
        case .yoga: 2.8
        case .pilates, .taiChi: 3
        case .flexibility: 2.3
        case .cooldown: 2
        case .soccer: 7
        case .basketball: 6.5
        case .tennis: 7.3
        case .badminton: 5.5
        case .cricket: 4.8
        case .golf: 4.3
        case .cardioDance: 6
        case .socialDance: 4.5
        case .other: 4
        }
    }

    /// Uses the average speed for running, walking and cycling when the distance is known.
    func met(speedKmh: Double?) -> Double {
        guard let speed = speedKmh, speed > 0 else { return defaultMET }
        switch self {
        case .indoorRun, .outdoorRun: return max(6, speed)
        case .indoorWalk, .outdoorWalk: return min(max(2, 2 + 0.3 * speed), 6)
        case .indoorCycle, .outdoorCycle:
            switch speed {
            case ..<16: return 4
            case ..<19: return 6.8
            case ..<22: return 8
            case ..<26: return 10
            default: return 12
            }
        default: return defaultMET
        }
    }
}
