import Foundation
import SwiftData

// MARK: - Value types (stored as JSON inside the models, which preserves order)

/// Weights are always stored in kilograms and converted for display.
nonisolated struct LoggedSet: Codable, Hashable, Sendable {
    var weight: Double
    var reps: Int

    var volume: Double { weight * Double(reps) }
    var estimatedOneRepMax: Double { weight * (1 + Double(reps) / 30) }
}

nonisolated struct LoggedExercise: Codable, Hashable, Sendable {
    var name: String
    var muscleGroup: String
    var sets: [LoggedSet]

    var volume: Double { sets.reduce(0) { $0 + $1.volume } }
}

nonisolated struct TemplateExercise: Codable, Hashable, Sendable {
    var name: String
    var muscleGroup: String
    var equipment: String
    var sets: Int
    var reps: Int
    var startWeight: Double
}

enum MuscleGroup {
    static let all = ["Chest", "Back", "Legs", "Shoulders", "Arms", "Custom"]
}

enum Equipment {
    static let all = ["Barbell", "Dumbbell", "Cable", "Machine", "Bodyweight"]
}

// MARK: - SwiftData models

@Model
final class Exercise {
    @Attribute(.unique) var id: UUID
    var name: String
    var muscleGroup: String
    var equipment: String
    /// Heaviest logged weight in kg; 0 when there is no record yet.
    var prWeight: Double
    var isCustom: Bool
    var createdAt: Date

    init(name: String, muscleGroup: String, equipment: String, prWeight: Double = 0, isCustom: Bool = false) {
        self.id = UUID()
        self.name = name
        self.muscleGroup = muscleGroup
        self.equipment = equipment
        self.prWeight = prWeight
        self.isCustom = isCustom
        self.createdAt = .now
    }

    var prText: String { prText(in: .kg) }

    func prText(in unit: WeightUnit) -> String {
        guard prWeight > 0 else { return "—" }
        return (equipment == "Bodyweight" ? "+" : "") + unit.label(prWeight)
    }
}

@Model
final class WorkoutTemplate {
    @Attribute(.unique) var id: UUID
    var title: String
    var muscles: String
    /// Estimated duration in minutes.
    var duration: Int
    var tag: String
    var colorHex: String
    var isCustom: Bool
    var createdAt: Date
    private var exercisesData: Data

    init(title: String, muscles: String, duration: Int, tag: String, colorHex: String,
         isCustom: Bool = false, exercises: [TemplateExercise], createdAt: Date = .now) {
        self.id = UUID()
        self.title = title
        self.muscles = muscles
        self.duration = duration
        self.tag = tag
        self.colorHex = colorHex
        self.isCustom = isCustom
        self.createdAt = createdAt
        self.exercisesData = (try? JSONEncoder().encode(exercises)) ?? Data()
    }

    var exercises: [TemplateExercise] {
        (try? JSONDecoder().decode([TemplateExercise].self, from: exercisesData)) ?? []
    }
}

@Model
final class WorkoutSession {
    @Attribute(.unique) var id: UUID
    var title: String
    var date: Date
    var durationSeconds: Int
    var totalVolume: Double
    var totalSets: Int
    var hasPR: Bool
    /// Set only on workouts finished with Health sync on, so sample data never reaches Apple Health.
    var needsHealthSync: Bool = false
    /// Set only on workouts imported from Apple Health, which have no logged sets.
    var healthKitID: UUID?
    var activeCalories: Double?
    /// Defaults make existing workouts migrate as strength training.
    var kindRaw: String = WorkoutKind.strength.rawValue
    var distanceMeters: Double?
    var caloriesEstimated: Bool = false
    var avgHeartRate: Double?
    var maxHeartRate: Double?
    var steps: Double?
    var flightsClimbed: Double?
    var elevationGainMeters: Double?
    var swimStrokes: Double?
    var avgPowerWatts: Double?
    var strideLengthMeters: Double?
    var groundContactMs: Double?
    var verticalOscillationCm: Double?
    var swimLaps: Int?
    /// Seconds spent in heart-rate zones 1 to 5.
    var heartZoneSeconds: [Int]?
    var dataSourceRaw: String?
    /// Created by the Health import rather than logged in IronLog. Only these follow deletions in Health.
    var importedFromHealth: Bool = false
    private var exercisesData: Data

    init(title: String, date: Date, durationSeconds: Int, exercises: [LoggedExercise], hasPR: Bool = false,
         kind: WorkoutKind = .strength) {
        self.kindRaw = kind.rawValue
        self.id = UUID()
        self.title = title
        self.date = date
        self.durationSeconds = durationSeconds
        self.totalVolume = exercises.reduce(0) { $0 + $1.volume }
        self.totalSets = exercises.reduce(0) { $0 + $1.sets.count }
        self.hasPR = hasPR
        self.exercisesData = (try? JSONEncoder().encode(exercises)) ?? Data()
    }

    var exercises: [LoggedExercise] {
        (try? JSONDecoder().decode([LoggedExercise].self, from: exercisesData)) ?? []
    }

    func replaceExercises(_ exercises: [LoggedExercise]) {
        totalVolume = exercises.reduce(0) { $0 + $1.volume }
        totalSets = exercises.reduce(0) { $0 + $1.sets.count }
        exercisesData = (try? JSONEncoder().encode(exercises)) ?? Data()
    }

    var durationText: String { "\(max(1, durationSeconds / 60)) min" }

    var caloriesText: String? { activeCalories.map { "\(Int($0.rounded())) kcal" } }

    var kind: WorkoutKind {
        get { WorkoutKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    var dataSource: WorkoutDataSource? {
        get { dataSourceRaw.flatMap(WorkoutDataSource.init) }
        set { dataSourceRaw = newValue?.rawValue }
    }

    var hasDistance: Bool { (distanceMeters ?? 0) > 0 }

    func distanceText(_ unit: WeightUnit) -> String? {
        guard let meters = distanceMeters, meters > 0 else { return nil }
        let value = unit.distance(fromMeters: meters)
        return "\(value.formatted(.number.precision(.fractionLength(0...2)))) \(unit.distanceLabel)"
    }

    /// Minutes and seconds per kilometre or mile.
    func paceText(_ unit: WeightUnit) -> String? {
        guard let meters = distanceMeters, meters > 0, durationSeconds > 0 else { return nil }
        let seconds = Int((Double(durationSeconds) / unit.distance(fromMeters: meters)).rounded())
        return String(format: "%d:%02d /%@", seconds / 60, seconds % 60, unit.distanceLabel)
    }

    func speedText(_ unit: WeightUnit) -> String? {
        guard let meters = distanceMeters, meters > 0, durationSeconds > 0 else { return nil }
        let speed = unit.distance(fromMeters: meters) / (Double(durationSeconds) / 3600)
        return "\(speed.formatted(.number.precision(.fractionLength(1)))) \(unit.distanceLabel)/h"
    }

    var heartRateText: String? { avgHeartRate.map { "\(Int($0.rounded())) bpm" } }

    /// Average speed in km/h, used to choose a calorie estimate.
    var speedKmh: Double? {
        guard let meters = distanceMeters, meters > 0, durationSeconds > 0 else { return nil }
        return meters / 1000 / (Double(durationSeconds) / 3600)
    }
}

enum WorkoutDataSource: String {
    case appleWatch, iPhone, health, manual

    var label: String {
        switch self {
        case .appleWatch: "From Apple Watch"
        case .iPhone: "From iPhone"
        case .health: "From Apple Health"
        case .manual: "Manual"
        }
    }
}

extension WeightUnit {
    /// Distances follow the weight setting: kilometres with kg, miles with lbs.
    var distanceLabel: String { self == .kg ? "km" : "mi" }

    func distance(fromMeters meters: Double) -> Double {
        self == .kg ? meters / 1000 : meters / 1609.344
    }

    func meters(from distance: Double) -> Double {
        self == .kg ? distance * 1000 : distance * 1609.344
    }
}

enum AttendanceStatus: String, CaseIterable, Identifiable {
    case workout, rest, skipped, slept, sick, travel

    var id: String { rawValue }

    var label: String {
        switch self {
        case .workout: "Workout"
        case .rest: "Sunday Leave"
        case .skipped: "Skipped"
        case .slept: "Slept"
        case .sick: "Sick / Injury"
        case .travel: "Travel"
        }
    }

    var shortLabel: String {
        switch self {
        case .workout: "Done"
        case .rest: "Leave"
        case .skipped: "Skip"
        case .slept: "Slept"
        case .sick: "Sick"
        case .travel: "Trip"
        }
    }

    var colorHex: String {
        switch self {
        case .workout: "#30D158"
        case .rest: "#0A84FF"
        case .skipped: "#FF9F0A"
        case .slept: "#BF5AF2"
        case .sick: "#FF453A"
        case .travel: "#14B8A6"
        }
    }

    var symbol: String {
        switch self {
        case .workout: "dumbbell.fill"
        case .rest: "sun.max.fill"
        case .skipped: "forward.fill"
        case .slept: "moon.zzz.fill"
        case .sick: "cross.case.fill"
        case .travel: "airplane"
        }
    }
}

@Model
final class AttendanceEntry {
    @Attribute(.unique) var id: UUID
    /// `yyyy-MM-dd`
    @Attribute(.unique) var dateKey: String
    var statusRaw: String
    var note: String
    @Relationship(deleteRule: .nullify) var session: WorkoutSession?

    init(dateKey: String, status: AttendanceStatus, note: String = "", session: WorkoutSession? = nil) {
        self.id = UUID()
        self.dateKey = dateKey
        self.statusRaw = status.rawValue
        self.note = note
        self.session = session
    }

    var status: AttendanceStatus {
        get { AttendanceStatus(rawValue: statusRaw) ?? .workout }
        set { statusRaw = newValue.rawValue }
    }
}

// MARK: - Date helpers

enum DateKey {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        return calendar
    }()

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func string(from date: Date) -> String { formatter.string(from: date) }
    static func date(from key: String) -> Date? { formatter.date(from: key) }
}

enum Streak {
    /// Workout days in the current run. Sunday leave keeps the run alive without
    /// adding to it, and an unmarked today doesn't break it.
    static func days(in entries: [AttendanceEntry], now: Date = .now) -> Int {
        let calendar = DateKey.calendar
        let statuses = Dictionary(entries.map { ($0.dateKey, $0.status) }, uniquingKeysWith: { first, _ in first })
        var day = now
        var count = 0
        if statuses[DateKey.string(from: day)] == nil {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        while let status = statuses[DateKey.string(from: day)], status == .workout || status == .rest {
            if status == .workout { count += 1 }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    /// Consecutive Mon–Sun weeks with at least one workout. A current week
    /// without a workout yet does not break the streak.
    static func weeks(in entries: [AttendanceEntry], now: Date = .now) -> Int {
        let calendar = DateKey.calendar
        func weekStart(_ date: Date) -> Date? { calendar.dateInterval(of: .weekOfYear, for: date)?.start }

        let active = Set(entries.filter { $0.status == .workout }
            .compactMap { DateKey.date(from: $0.dateKey) }
            .compactMap(weekStart))
        guard var week = weekStart(now) else { return 0 }

        func previous(_ date: Date) -> Date? {
            calendar.date(byAdding: .weekOfYear, value: -1, to: date).flatMap(weekStart)
        }
        if !active.contains(week), let last = previous(week) { week = last }

        var count = 0
        while active.contains(week) {
            count += 1
            guard let last = previous(week) else { break }
            week = last
        }
        return count
    }
}

// MARK: - Sample data

enum SeedData {
    static func seedIfNeeded(_ context: ModelContext) throws {
        let removedLegacyHistory = try removeLegacySampleHistory(context)
        let isEmpty = try context.fetchCount(FetchDescriptor<Exercise>()) == 0
            && context.fetchCount(FetchDescriptor<WorkoutTemplate>()) == 0
            && context.fetchCount(FetchDescriptor<WorkoutSession>()) == 0
            && context.fetchCount(FetchDescriptor<AttendanceEntry>()) == 0

        if isEmpty {
            for item in library {
                context.insert(Exercise(name: item.0, muscleGroup: item.1, equipment: item.2, prWeight: item.3))
            }
            for (index, template) in templates.enumerated() {
                context.insert(WorkoutTemplate(
                    title: template.title, muscles: template.muscles, duration: template.minutes,
                    tag: template.tag, colorHex: template.color, exercises: template.exercises,
                    createdAt: Date(timeIntervalSince1970: Double(index))
                ))
            }
        }

        if removedLegacyHistory || isEmpty {
            try context.save()
        }
    }

    private static func removeLegacySampleHistory(_ context: ModelContext) throws -> Bool {
        let storedTemplates = try context.fetch(FetchDescriptor<WorkoutTemplate>())
        let seededTemplateCount = templates.enumerated().filter { item in
            storedTemplates.contains {
                $0.title == item.element.title
                    && $0.createdAt == Date(timeIntervalSince1970: Double(item.offset))
            }
        }.count
        guard seededTemplateCount >= 3 else { return false }

        let entries = try context.fetch(FetchDescriptor<AttendanceEntry>())
        let entriesByDate = Dictionary(entries.map { ($0.dateKey, $0) }, uniquingKeysWith: { first, _ in first })
        let calendar = DateKey.calendar
        let candidateShifts = Set(days.flatMap { day -> [Int] in
            guard let originalDate = DateKey.date(from: day.key) else { return [] }
            return entries.compactMap { entry -> Int? in
                guard entry.status == day.status, entry.note == day.note,
                      let entryDate = DateKey.date(from: entry.dateKey),
                      let offset = calendar.dateComponents([.day], from: originalDate, to: entryDate).day,
                      offset.isMultiple(of: 7) else { return nil }
                return offset
            }
        })
        let bestShift = candidateShifts
            .map { shift in
                let matchingDays = days.filter { day in
                    guard let originalDate = DateKey.date(from: day.key),
                          let shiftedDate = calendar.date(byAdding: .day, value: shift, to: originalDate),
                          let entry = entriesByDate[DateKey.string(from: shiftedDate)] else { return false }
                    return entry.status == day.status && entry.note == day.note
                }.count
                return (shift, matchingDays)
            }
            .max { $0.1 < $1.1 }
        guard let (shift, matchingDays) = bestShift, matchingDays >= 10 else { return false }

        let workoutCount = days.filter { $0.template != nil }.count
        var workoutIndex = 0
        var removedHistory = false
        for day in days {
            let currentWorkoutIndex = workoutIndex
            if day.template != nil { workoutIndex += 1 }

            guard let originalDate = DateKey.date(from: day.key),
                  let date = calendar.date(byAdding: .day, value: shift, to: originalDate),
                  let entry = entriesByDate[DateKey.string(from: date)],
                  entry.status == day.status, entry.note == day.note else { continue }

            if let templateIndex = day.template {
                let progress = Double(currentWorkoutIndex) / Double(max(1, workoutCount - 1))
                let expectedExercises = templates[templateIndex].exercises.map { exercise in
                    let raw = exercise.startWeight * (0.86 + 0.14 * progress)
                    let weight = (raw / 2.5).rounded() * 2.5
                    return LoggedExercise(
                        name: exercise.name,
                        muscleGroup: exercise.muscleGroup,
                        sets: (0..<exercise.sets).map {
                            LoggedSet(weight: weight, reps: max(3, exercise.reps - $0))
                        }
                    )
                }
                guard let session = entry.session,
                      isLegacySample(session, day: day, date: date, exercises: expectedExercises) else { continue }
                context.delete(session)
            } else if entry.session != nil {
                continue
            }

            context.delete(entry)
            removedHistory = true
        }
        return removedHistory
    }

    private static func isLegacySample(
        _ session: WorkoutSession,
        day: Day,
        date: Date,
        exercises: [LoggedExercise]
    ) -> Bool {
        let components = DateKey.calendar.dateComponents([.hour, .minute, .second], from: session.date)
        return session.title == day.title
            && DateKey.string(from: session.date) == DateKey.string(from: date)
            && components.hour == 7 && components.minute == 0 && components.second == 0
            && session.durationSeconds == day.minutes * 60
            && session.hasPR == day.note.contains("PR")
            && !session.needsHealthSync
            && session.exercises == exercises
    }

    private static let library: [(String, String, String, Double)] = [
        ("Barbell Bench Press", "Chest", "Barbell", 95),
        ("Incline Dumbbell Press", "Chest", "Dumbbell", 35),
        ("Cable Chest Fly", "Chest", "Cable", 22.5),
        ("Weighted Pull-Ups", "Back", "Bodyweight", 20),
        ("Barbell Bent-Over Row", "Back", "Barbell", 90),
        ("Lat Pulldown", "Back", "Cable", 70),
        ("Barbell Back Squat", "Legs", "Barbell", 130),
        ("Romanian Deadlift", "Legs", "Barbell", 115),
        ("Leg Press", "Legs", "Machine", 220),
        ("Overhead Press", "Shoulders", "Barbell", 62.5),
        ("Cable Lateral Raises", "Shoulders", "Cable", 12.5),
        ("EZ-Bar Bicep Curl", "Arms", "Barbell", 42.5),
        ("Tricep Rope Pushdown", "Arms", "Cable", 35),
    ]

    private struct TemplateSeed {
        let title: String, muscles: String, minutes: Int, tag: String, color: String
        let exercises: [TemplateExercise]
    }

    private static func ex(_ name: String, _ muscle: String, _ equipment: String,
                           _ sets: Int, _ reps: Int, _ weight: Double) -> TemplateExercise {
        TemplateExercise(name: name, muscleGroup: muscle, equipment: equipment,
                         sets: sets, reps: reps, startWeight: weight)
    }

    private static let templates: [TemplateSeed] = [
        TemplateSeed(title: "Push Day A", muscles: "Chest · Shoulders · Triceps", minutes: 50,
                     tag: "Hypertrophy", color: "#30D158", exercises: [
            ex("Barbell Bench Press", "Chest", "Barbell", 4, 8, 85),
            ex("Incline Dumbbell Press", "Chest", "Dumbbell", 3, 10, 32.5),
            ex("Cable Lateral Raises", "Shoulders", "Cable", 3, 15, 10),
            ex("Tricep Rope Pushdown", "Arms", "Cable", 3, 12, 27.5),
        ]),
        TemplateSeed(title: "Pull Day A", muscles: "Back · Biceps · Rear Delts", minutes: 55,
                     tag: "Strength", color: "#0A84FF", exercises: [
            ex("Weighted Pull-Ups", "Back", "Bodyweight", 3, 8, 20),
            ex("Barbell Bent-Over Row", "Back", "Barbell", 4, 8, 80),
            ex("EZ-Bar Bicep Curl", "Arms", "Barbell", 3, 10, 37.5),
        ]),
        TemplateSeed(title: "Leg Day", muscles: "Quads · Hamstrings · Calves", minutes: 60,
                     tag: "Volume", color: "#FF9F0A", exercises: [
            ex("Barbell Back Squat", "Legs", "Barbell", 4, 6, 120),
            ex("Romanian Deadlift", "Legs", "Barbell", 3, 8, 100),
            ex("Leg Press", "Legs", "Machine", 3, 12, 200),
        ]),
        TemplateSeed(title: "Upper Body Power", muscles: "Chest · Back · Shoulders", minutes: 55,
                     tag: "Power", color: "#BF5AF2", exercises: [
            ex("Overhead Press", "Shoulders", "Barbell", 4, 6, 55),
            ex("Barbell Bench Press", "Chest", "Barbell", 4, 5, 90),
            ex("Lat Pulldown", "Back", "Cable", 3, 10, 70),
        ]),
        TemplateSeed(title: "Lower Body Hypertrophy", muscles: "Glutes · Quads · Hamstrings", minutes: 50,
                     tag: "Hypertrophy", color: "#FF453A", exercises: [
            ex("Leg Press", "Legs", "Machine", 4, 12, 210),
            ex("Romanian Deadlift", "Legs", "Barbell", 4, 10, 95),
        ]),
        TemplateSeed(title: "Full Body Express", muscles: "Full Body Compound Focus", minutes: 45,
                     tag: "Express", color: "#64D2FF", exercises: [
            ex("Barbell Back Squat", "Legs", "Barbell", 3, 8, 105),
            ex("Incline Dumbbell Press", "Chest", "Dumbbell", 3, 10, 30),
            ex("Lat Pulldown", "Back", "Cable", 3, 12, 65),
        ]),
    ]

    private struct Day {
        let key: String, status: AttendanceStatus, note: String
        var title = "", template: Int? = nil, minutes = 0

        init(_ key: String, _ status: AttendanceStatus, _ note: String) {
            self.key = key; self.status = status; self.note = note
        }

        init(_ key: String, _ title: String, _ template: Int, _ minutes: Int, note: String? = nil) {
            self.key = key; self.status = .workout; self.note = note ?? title
            self.title = title; self.template = template; self.minutes = minutes
        }
    }

    /// `template` is an index into `templates`.
    private static let days: [Day] = [
        Day("2026-11-17", "Push Day A", 0, 48),
        Day("2026-11-19", "Leg Day", 2, 57),
        Day("2026-11-21", "Upper Body Power", 3, 51),
        Day("2026-11-22", .rest, "Sunday leave"),
        Day("2026-11-24", "Push Day A", 0, 50),
        Day("2026-11-26", "Pull Day A", 1, 52),
        Day("2026-11-28", .skipped, "Rainy evening, stayed home"),
        Day("2026-11-29", .rest, "Sunday leave"),
        Day("2026-11-30", "Leg Day", 2, 59),
        Day("2026-12-01", "Push Day A", 0, 51, note: "Solid bench sets"),
        Day("2026-12-02", "Pull Day A", 1, 55),
        Day("2026-12-03", .slept, "Overslept after late deployment"),
        Day("2026-12-04", "Leg Day", 2, 60),
        Day("2026-12-05", .skipped, "Friends dinner, skipped evening session"),
        Day("2026-12-06", .rest, "Sunday leave"),
        Day("2026-12-07", "Upper Body Power", 3, 52),
        Day("2026-12-08", "Lower Body Hypertrophy", 4, 49),
        Day("2026-12-09", .travel, "Work trip to Bengaluru"),
        Day("2026-12-10", .travel, "Hotel stay, no gym access"),
        Day("2026-12-11", "Full Body Express", 5, 44),
        Day("2026-12-12", "Push Day A", 0, 53),
        Day("2026-12-13", .rest, "Sunday family leave"),
        Day("2026-12-14", .sick, "Mild fever, took recovery day"),
        Day("2026-12-15", "Pull Day B", 1, 50),
        Day("2026-12-16", "Leg Day", 2, 58),
        Day("2026-12-17", .slept, "Slept through 6 AM alarm"),
        Day("2026-12-18", "Upper Body Power", 3, 54),
        Day("2026-12-19", "Upper Body Hypertrophy", 3, 58),
        Day("2026-12-20", .rest, "Sunday leave"),
        Day("2026-12-21", .skipped, "Low energy after weekend"),
        Day("2026-12-22", "Push Day A", 0, 49, note: "PR on bench!"),
        Day("2026-12-24", "Legs (Quad Focus)", 2, 61),
        Day("2026-12-25", .rest, "Holiday leave"),
        Day("2026-12-26", "Pull Day B", 1, 54, note: "PR on pull-ups"),
        Day("2026-12-27", .rest, "Sunday leave"),
    ]
}
