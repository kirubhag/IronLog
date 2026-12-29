import Combine
import Foundation
import HealthKit
import SwiftData

/// Progress of the current (or last) Apple Health sync, shown on the Profile screen.
final class HealthSyncStatus: ObservableObject {
    static let shared = HealthSyncStatus()

    @Published fileprivate(set) var isSyncing = false
    /// 0...1
    @Published fileprivate(set) var progress = 0.0
    /// Empty until the first sync since launch.
    @Published fileprivate(set) var message = ""

    fileprivate func update(_ progress: Double, _ message: String) {
        self.progress = progress
        self.message = message
    }
}

/// Writes finished workouts (with estimated active calories) to Apple Health,
/// imports workouts recorded there, and reads body weight for the calorie estimate.
enum HealthKitManager {
    private static let store = HKHealthStore()
    private static let workoutType = HKObjectType.workoutType()
    private static let energyType = HKQuantityType(.activeEnergyBurned)
    private static let bodyMassType = HKQuantityType(.bodyMass)
    private static let anchorKey = "healthWorkoutAnchor"
    private static let stepType = HKQuantityType(.stepCount)
    private static let distanceType = HKQuantityType(.distanceWalkingRunning)
    private static let exerciseType = HKQuantityType(.appleExerciseTime)

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Today's dashboard numbers. Anything missing or not shared reads as zero.
    static func todayMetrics() async -> HealthMetrics {
        var metrics = HealthMetrics()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)

        let steps = await dailySteps(since: calendar.date(byAdding: .day, value: -7, to: today) ?? today)
        metrics.steps = steps[today] ?? 0
        // An unfinished today doesn't break the streak.
        var day = today
        if metrics.steps < metrics.stepGoal { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        while metrics.stepStreakDays < 7, steps[day] ?? 0 >= metrics.stepGoal {
            metrics.stepStreakDays += 1
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }

        metrics.distanceKm = await todaySum(distanceType, unit: .meterUnit(with: .kilo))
        metrics.moveKcal = await todaySum(energyType, unit: .kilocalorie())
        metrics.exerciseMinutes = await todaySum(exerciseType, unit: .minute())

        // Activity summaries (mostly from Apple Watch) carry stand hours and the user's own goals.
        var components = calendar.dateComponents([.era, .year, .month, .day], from: .now)
        components.calendar = calendar
        let query = HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: components))
        if let summary = try? await query.result(for: store).first {
            metrics.moveKcal = summary.activeEnergyBurned.doubleValue(for: .kilocalorie())
            metrics.exerciseMinutes = summary.appleExerciseTime.doubleValue(for: .minute())
            metrics.standHours = summary.appleStandHours.doubleValue(for: .count())
            let moveGoal = summary.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie())
            if moveGoal > 0 { metrics.moveGoal = moveGoal }
            if let goal = summary.exerciseTimeGoal?.doubleValue(for: .minute()), goal > 0 { metrics.exerciseGoal = goal }
            if let goal = summary.standHoursGoal?.doubleValue(for: .count()), goal > 0 { metrics.standGoal = goal }
        }
        return metrics
    }

    private static func todaySum(_ type: HKQuantityType, unit: HKUnit) async -> Double {
        let start = Calendar.current.startOfDay(for: .now)
        let query = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .cumulativeSum
        )
        return (try? await query.result(for: store))?.sumQuantity()?.doubleValue(for: unit) ?? 0
    }

    private static func dailySteps(since start: Date) async -> [Date: Int] {
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: stepType,
                                       predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1)
        )
        let statistics = (try? await query.result(for: store))?.statistics() ?? []
        return Dictionary(statistics.map {
            ($0.startDate, Int($0.sumQuantity()?.doubleValue(for: .count()) ?? 0))
        }, uniquingKeysWith: +)
    }

    /// Asks for permission. Returns whether IronLog may save workouts;
    /// calories, body weight and importing are optional extras.
    static func requestAccess() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        do {
            try await store.requestAuthorization(toShare: [workoutType, energyType],
                                                 read: [workoutType, energyType, bodyMassType, stepType,
                                                        distanceType, exerciseType,
                                                        HKObjectType.activitySummaryType()])
            return store.authorizationStatus(for: workoutType) == .sharingAuthorized
        } catch {
            return false
        }
    }

    /// Latest body weight in kg. Also `nil` when read access is denied, because
    /// HealthKit doesn't reveal the difference.
    static func latestBodyWeight() async -> Double? {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: bodyMassType)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        return try? await query.result(for: store).first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
    }

    /// Strength training is about 5 MET; subtracting 1 leaves out resting energy.
    static func estimatedActiveCalories(bodyWeight: Double, durationSeconds: Int) -> Double {
        (5.0 - 1.0) * bodyWeight * Double(durationSeconds) / 3600
    }

    /// Two-way sync: saves workouts waiting for Health, then imports Health's workouts.
    /// Returns `false` if any workout couldn't be saved; those stay queued for next time.
    @discardableResult
    static func sync(_ context: ModelContext) async -> Bool {
        let status = HealthSyncStatus.shared
        guard !status.isSyncing, HKHealthStore.isHealthDataAvailable() else { return true }
        status.isSyncing = true
        defer { status.isSyncing = false }

        status.update(0, "Preparing…")
        // Only prompts for types the user hasn't been asked about yet.
        _ = await requestAccess()

        let exported = await exportPending(context, status: status)
        do {
            let removed = try await removeDeletedWorkouts(context)
            let (added, fromOtherApps) = try await importWorkouts(context, status: status)
            var changes: [String] = []
            if added > 0 { changes.append("Imported \(added)") }
            if removed > 0 { changes.append("Removed \(removed)") }
            var result = changes.isEmpty ? "Up to date" : changes.joined(separator: ", ")
            // HealthKit hides a denied read permission, so an empty result is the only clue.
            if changes.isEmpty, fromOtherApps == 0 {
                result = "No workouts from other apps. Check access in Health › Sharing › Apps › IronLog"
            }
            let time = Date.now.formatted(date: .omitted, time: .shortened)
            status.update(1, exported ? "\(result) · \(time)" : "\(result). Some couldn't be saved to Health.")
        } catch {
            context.rollback()
            status.update(0, "Couldn't read workouts from Health. Try again.")
        }
        return exported
    }

    /// The first half of the progress bar.
    private static func exportPending(_ context: ModelContext, status: HealthSyncStatus) async -> Bool {
        let descriptor = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.needsHealthSync })
        guard let pending = try? context.fetch(descriptor) else { return false }
        guard !pending.isEmpty else { return true }

        let bodyWeight = await latestBodyWeight()
        var succeeded = true
        for (index, session) in pending.enumerated() {
            status.update(0.5 * Double(index) / Double(pending.count),
                          "Saving workout \(index + 1) of \(pending.count)…")
            do {
                try await save(session, bodyWeight: bodyWeight)
                session.needsHealthSync = false
                try context.save()
            } catch {
                succeeded = false
            }
        }
        return succeeded
    }

    /// Removes imported workouts that have since been deleted in Health. Uses HealthKit's
    /// deletion records, so losing read access never looks like a deletion.
    private static func removeDeletedWorkouts(_ context: ModelContext) async throws -> Int {
        let anchor = UserDefaults.standard.data(forKey: anchorKey).flatMap {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0)
        }
        let changes = try await HKAnchoredObjectQueryDescriptor(predicates: [.workout()], anchor: anchor)
            .result(for: store)
        let deleted = Set(changes.deletedObjects.map(\.uuid))

        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        // Workouts with sets the user logged are kept.
        let removed = sessions.filter { $0.totalSets == 0 && $0.healthKitID.map(deleted.contains) == true }
        if !removed.isEmpty {
            let removedIDs = Set(removed.map(\.id))
            let remaining = sessions.filter { !removedIDs.contains($0.id) }
            for entry in try context.fetch(FetchDescriptor<AttendanceEntry>()) {
                guard let session = entry.session, removedIDs.contains(session.id) else { continue }
                // An entry the import created has the workout's title as its note.
                let isAutomatic = entry.status == .workout && entry.note == session.title
                let replacement = remaining.first { DateKey.string(from: $0.date) == entry.dateKey }
                entry.session = replacement
                if isAutomatic {
                    if let replacement { entry.note = replacement.title } else { context.delete(entry) }
                }
            }
            removed.forEach(context.delete)
            try context.save()
        }

        let data = try NSKeyedArchiver.archivedData(withRootObject: changes.newAnchor, requiringSecureCoding: true)
        UserDefaults.standard.set(data, forKey: anchorKey)
        return removed.count
    }

    /// The second half of the progress bar. Returns how many workouts were added, and how
    /// many in Health came from other apps. Days already marked by the user keep their status.
    private static func importWorkouts(_ context: ModelContext, status: HealthSyncStatus)
        async throws -> (added: Int, fromOtherApps: Int) {
        status.update(0.5, "Reading from Apple Health…")
        let query = HKSampleQueryDescriptor(predicates: [.workout()],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        let workouts = try await query.result(for: store)

        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        let imported = Set(sessions.compactMap(\.healthKitID))
        let local = Set(sessions.map(\.id.uuidString))
        let new = workouts.filter { workout in
            // Skips workouts IronLog itself saved to Health.
            let syncID = workout.metadata?[HKMetadataKeySyncIdentifier] as? String
            return !imported.contains(workout.uuid) && !local.contains(syncID ?? "")
        }
        let fromOtherApps = workouts.filter { $0.sourceRevision.source != HKSource.default() }.count
        guard !new.isEmpty else { return (0, fromOtherApps) }

        let entries = try context.fetch(FetchDescriptor<AttendanceEntry>())
        var days = Dictionary(entries.map { ($0.dateKey, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, workout) in new.enumerated() {
            let title = workout.metadata?[HKMetadataKeyWorkoutBrandName] as? String
                ?? name(of: workout.workoutActivityType)
            let session = WorkoutSession(title: title, date: workout.startDate,
                                         durationSeconds: Int(workout.duration), exercises: [])
            session.healthKitID = workout.uuid
            session.activeCalories = workout.statistics(for: energyType)?
                .sumQuantity()?.doubleValue(for: .kilocalorie())
            context.insert(session)

            let key = DateKey.string(from: workout.startDate)
            if let entry = days[key] {
                if entry.status == .workout, entry.session == nil { entry.session = session }
            } else {
                let entry = AttendanceEntry(dateKey: key, status: .workout, note: title, session: session)
                context.insert(entry)
                days[key] = entry
            }

            if index.isMultiple(of: 10) || index == new.count - 1 {
                status.update(0.5 + 0.5 * Double(index + 1) / Double(new.count),
                              "Importing \(index + 1) of \(new.count)…")
                // Gives the progress bar a chance to redraw during large imports.
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        try context.save()
        return (new.count, fromOtherApps)
    }

    private static func name(of activity: HKWorkoutActivityType) -> String {
        switch activity {
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength Training"
        case .running: "Running"
        case .walking: "Walking"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .hiking: "Hiking"
        case .rowing: "Rowing"
        case .elliptical: "Elliptical"
        case .highIntensityIntervalTraining: "HIIT"
        case .coreTraining: "Core Training"
        case .cardioDance, .socialDance: "Dance"
        default: "Workout"
        }
    }

    private static func save(_ session: WorkoutSession, bodyWeight: Double?) async throws {
        let start = session.date
        let seconds = max(1, session.durationSeconds)
        let end = start.addingTimeInterval(Double(seconds))

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())

        try await builder.beginCollection(at: start)
        if let bodyWeight, store.authorizationStatus(for: energyType) == .sharingAuthorized {
            let calories = estimatedActiveCalories(bodyWeight: bodyWeight, durationSeconds: seconds)
            try await builder.addSamples([HKQuantitySample(
                type: energyType, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: calories),
                start: start, end: end,
                metadata: syncMetadata("\(session.id.uuidString)-energy")
            )])
        }
        var metadata = syncMetadata(session.id.uuidString)
        metadata[HKMetadataKeyWorkoutBrandName] = session.title
        try await builder.addMetadata(metadata)
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }

    /// A stable identifier makes Health replace a re-sent sample instead of duplicating it.
    private static func syncMetadata(_ identifier: String) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: identifier, HKMetadataKeySyncVersion: 1]
    }
}
