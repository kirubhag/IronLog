import Combine
import Foundation
import SwiftData

struct ActiveSet: Codable, Identifiable {
    var id = UUID()
    var previous: LoggedSet?
    /// Kilograms
    var weight: Double
    var reps: Int
    var done = false
}

struct ActiveExercise: Codable, Identifiable {
    var id = UUID()
    var name: String
    var muscleGroup: String
    var equipment: String
    var sets: [ActiveSet]
}

struct ActiveWorkout: Codable {
    var title: String
    var startedAt = Date()
    var exercises: [ActiveExercise] = []
    /// Optional so a workout saved by an older version still decodes.
    var kind: WorkoutKind?
    var distanceMeters: Double?
    var distanceSourceRaw: String?

    var workoutKind: WorkoutKind { kind ?? .strength }
    var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    var doneSets: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.done).count } }
}

/// Owns the in-progress workout. It is saved on every change, so a session
/// survives the app being closed mid-workout.
final class WorkoutStore: ObservableObject {
    private static let storageKey = "activeWorkout"

    @Published var active: ActiveWorkout? { didSet { persist() } }
    @Published private(set) var restEndsAt: Date?
    /// The just-finished activity, shown as a summary sheet.
    @Published var summary: WorkoutSession?

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey) {
            active = try? JSONDecoder().decode(ActiveWorkout.self, from: data)
        }
    }

    private func persist() {
        if let active, let data = try? JSONEncoder().encode(active) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        }
    }

    // MARK: Session

    func start(_ template: WorkoutTemplate, context: ModelContext) {
        let history = Self.history(context)
        restEndsAt = nil
        active = ActiveWorkout(title: template.title, exercises: template.exercises.map {
            Self.makeExercise(name: $0.name, muscle: $0.muscleGroup, equipment: $0.equipment,
                              sets: $0.sets, reps: $0.reps, weight: $0.startWeight, history: history)
        })
    }

    func startEmpty() {
        restEndsAt = nil
        active = ActiveWorkout(title: "Quick Workout")
    }

    /// Strength kinds log sets; every other kind is a timer with optional distance.
    func startActivity(_ kind: WorkoutKind) {
        restEndsAt = nil
        active = ActiveWorkout(title: kind.name, kind: kind)
    }

    func setDistance(meters: Double?, source: WorkoutDataSource = .manual) {
        active?.distanceMeters = meters
        active?.distanceSourceRaw = source.rawValue
    }

    func add(_ exercise: Exercise, context: ModelContext) {
        active?.exercises.append(Self.makeExercise(
            name: exercise.name, muscle: exercise.muscleGroup, equipment: exercise.equipment,
            sets: 3, reps: 10, weight: exercise.equipment == "Bodyweight" ? 0 : 20,
            history: Self.history(context)
        ))
    }

    func discard() {
        active = nil
        restEndsAt = nil
    }

    /// Saves completed sets, updates PRs and marks the day in the attendance log.
    func finish(context: ModelContext, syncToHealth: Bool) throws -> WorkoutSession? {
        guard let workout = active else { return nil }
        let kind = workout.workoutKind
        let logs = kind.isStrength ? workout.exercises.compactMap { exercise -> LoggedExercise? in
            let sets = exercise.sets.filter { $0.done && $0.reps > 0 }
                .map { LoggedSet(weight: $0.weight, reps: $0.reps) }
            guard !sets.isEmpty else { return nil }
            return LoggedExercise(name: exercise.name, muscleGroup: exercise.muscleGroup, sets: sets)
        } : []
        guard !logs.isEmpty || !kind.isStrength else { return nil }

        let hasPR = try Self.recordPRs(logs, context: context)
        let session = WorkoutSession(
            title: workout.title, date: workout.startedAt,
            durationSeconds: Int(Date.now.timeIntervalSince(workout.startedAt)),
            exercises: logs, hasPR: hasPR, kind: kind
        )
        if let meters = workout.distanceMeters, meters > 0, kind.tracksDistance {
            session.distanceMeters = meters
            session.dataSource = workout.distanceSourceRaw.flatMap(WorkoutDataSource.init) ?? .manual
        }
        session.needsHealthSync = syncToHealth
        context.insert(session)

        let key = DateKey.string(from: workout.startedAt)
        let descriptor = FetchDescriptor<AttendanceEntry>(predicate: #Predicate { $0.dateKey == key })
        if let entry = try context.fetch(descriptor).first {
            entry.status = .workout
            entry.session = session
            if entry.note.isEmpty { entry.note = workout.title }
        } else {
            context.insert(AttendanceEntry(dateKey: key, status: .workout, note: workout.title, session: session))
        }

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        discard()
        return session
    }

    // MARK: Sets

    func addSet(to exerciseID: UUID) {
        guard let index = active?.exercises.firstIndex(where: { $0.id == exerciseID }),
              let last = active?.exercises[index].sets.last else { return }
        active?.exercises[index].sets.append(ActiveSet(weight: last.weight, reps: last.reps))
    }

    /// Removing the last set removes the exercise.
    func removeSet(_ setID: UUID, from exerciseID: UUID) {
        guard let index = active?.exercises.firstIndex(where: { $0.id == exerciseID }) else { return }
        active?.exercises[index].sets.removeAll { $0.id == setID }
        if active?.exercises[index].sets.isEmpty == true { active?.exercises.remove(at: index) }
    }

    func bumpWeight(of setID: UUID, by delta: Double, unit: WeightUnit) {
        guard let workout = active else { return }
        for (e, exercise) in workout.exercises.enumerated() {
            if let s = exercise.sets.firstIndex(where: { $0.id == setID }) {
                let value = unit.fromKg(exercise.sets[s].weight) + delta
                active?.exercises[e].sets[s].weight = unit.toKg(max(0, value))
                return
            }
        }
    }

    // MARK: Rest timer

    func startRest(seconds: Int) { restEndsAt = .now.addingTimeInterval(Double(seconds)) }
    func skipRest() { restEndsAt = nil }

    func adjustRest(by seconds: Int) {
        guard let end = restEndsAt else { return }
        let updated = end.addingTimeInterval(Double(seconds))
        restEndsAt = updated > .now ? updated : nil
    }

    // MARK: Helpers

    /// Raises exercise records from the logged sets. Returns whether an existing record was beaten.
    static func recordPRs(_ logs: [LoggedExercise], context: ModelContext) throws -> Bool {
        var hasPR = false
        let library = try context.fetch(FetchDescriptor<Exercise>())
        for log in logs {
            guard let exercise = library.first(where: { $0.name == log.name }),
                  let best = log.sets.map(\.weight).max(), best > exercise.prWeight else { continue }
            if exercise.prWeight > 0 { hasPR = true }
            exercise.prWeight = best
        }
        return hasPR
    }

    private static func history(_ context: ModelContext) -> [WorkoutSession] {
        (try? context.fetch(FetchDescriptor<WorkoutSession>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
    }

    private static func makeExercise(name: String, muscle: String, equipment: String, sets: Int, reps: Int,
                                     weight: Double, history: [WorkoutSession]) -> ActiveExercise {
        var previous: [LoggedSet] = []
        for session in history {
            if let match = session.exercises.first(where: { $0.name == name }) {
                previous = match.sets
                break
            }
        }
        return ActiveExercise(name: name, muscleGroup: muscle, equipment: equipment, sets: (0..<max(1, sets)).map { index in
            let last = index < previous.count ? previous[index] : nil
            return ActiveSet(previous: last, weight: last?.weight ?? previous.last?.weight ?? weight, reps: last?.reps ?? reps)
        })
    }
}
