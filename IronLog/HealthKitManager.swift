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
    private static let heartRateType = HKQuantityType(.heartRate)
    private static let flightsType = HKQuantityType(.flightsClimbed)
    private static let strokeType = HKQuantityType(.swimmingStrokeCount)
    private static let runningPowerType = HKQuantityType(.runningPower)
    private static let cyclingPowerType = HKQuantityType(.cyclingPower)
    private static let strideType = HKQuantityType(.runningStrideLength)
    private static let contactType = HKQuantityType(.runningGroundContactTime)
    private static let oscillationType = HKQuantityType(.runningVerticalOscillation)
    private static var extraTypes: [HKQuantityType] {
        [stepType, flightsType, strokeType, runningPowerType, cyclingPowerType, strideType, contactType, oscillationType]
    }
    private static let distanceTypes = [distanceType, HKQuantityType(.distanceCycling), HKQuantityType(.distanceSwimming)]

    /// What Health measured for a workout, as opposed to IronLog's own estimate.
    struct Measured {
        var distanceMeters = 0.0
        var calories = 0.0
        var avgHeartRate: Double?
        var maxHeartRate: Double?
        var steps: Double?
        var flights: Double?
        var strokes: Double?
        var avgPower: Double?
        var strideLength: Double?
        var groundContact: Double?
        var verticalOscillation: Double?
    }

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
    private static var shareTypes: Set<HKSampleType> { Set([workoutType, energyType] + distanceTypes) }
    private static var readTypes: Set<HKObjectType> {
        Set([workoutType, energyType, bodyMassType, stepType, exerciseType, heartRateType,
             HKObjectType.activitySummaryType(), HKCharacteristicType(.dateOfBirth)] + distanceTypes + extraTypes)
    }

    /// `true` when Health still has types IronLog hasn't asked about, for example after an update.
    /// Types the user already answered are never shown again; those are changed in the Health app.
    static func hasUnansweredAccess() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: shareTypes, read: readTypes)
        return status == .shouldRequest
    }

    static func requestAccess() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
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
    static func estimatedActiveCalories(bodyWeight: Double, durationSeconds: Int, met: Double = 5) -> Double {
        (met - 1) * bodyWeight * Double(durationSeconds) / 3600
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
        markLegacyImports(context)

        let exported = await exportPending(context, status: status)
        do {
            let removed = try await removeDeletedWorkouts(context)
            let (added, fromOtherApps) = try await importWorkouts(context, status: status)
            await refreshRecent(context)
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
                try await save(session, bodyWeight: bodyWeight, context: context)
                session.needsHealthSync = false
                try context.save()
            } catch {
                succeeded = false
            }
        }
        return succeeded
    }

    /// Workouts imported before IronLog recorded where a workout came from.
    private static func markLegacyImports(_ context: ModelContext) {
        let descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.healthKitID != nil && $0.dataSourceRaw == nil && !$0.importedFromHealth }
        )
        guard let legacy = try? context.fetch(descriptor), !legacy.isEmpty else { return }
        legacy.forEach { $0.importedFromHealth = true }
        try? context.save()
    }

    /// Fills in measured data for workouts logged in IronLog in the last day.
    private static func refreshRecent(_ context: ModelContext) async {
        let since = Date.now.addingTimeInterval(-86_400)
        let descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.date >= since && !$0.importedFromHealth && !$0.needsHealthSync }
        )
        for session in (try? context.fetch(descriptor)) ?? [] { await refresh(session, context: context) }

        // Runs and rides still missing distance, for example from before distance access was granted.
        let month = Date.now.addingTimeInterval(-30 * 86_400)
        let older = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.date >= month && $0.distanceMeters == nil })
        for session in (try? context.fetch(older)) ?? [] where session.kind.tracksDistance {
            await refresh(session, context: context)
        }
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
        // Workouts with sets the user logged are kept, and so are ones recorded in IronLog.
        let removed = sessions.filter {
            $0.importedFromHealth && $0.totalSets == 0 && $0.healthKitID.map(deleted.contains) == true
        }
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

        // Imports made before workout kinds existed are all marked strength; correct them.
        let byID = Dictionary(workouts.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        for session in sessions where session.importedFromHealth && session.dataSourceRaw == nil {
            guard let id = session.healthKitID, let workout = byID[id] else { continue }
            session.kind = kind(of: workout)
            apply(workout, to: session)
        }
        let new = workouts.filter { workout in
            // Skips workouts IronLog itself saved to Health.
            let syncID = workout.metadata?[HKMetadataKeySyncIdentifier] as? String
            return !imported.contains(workout.uuid) && !local.contains(syncID ?? "")
        }
        let fromOtherApps = workouts.filter { $0.sourceRevision.source != HKSource.default() }.count
        guard !new.isEmpty else {
            try context.save()
            return (0, fromOtherApps)
        }

        let entries = try context.fetch(FetchDescriptor<AttendanceEntry>())
        var days = Dictionary(entries.map { ($0.dateKey, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, workout) in new.enumerated() {
            let workoutKind = kind(of: workout)
            let title = workout.metadata?[HKMetadataKeyWorkoutBrandName] as? String ?? workoutKind.name
            let session = WorkoutSession(title: title, date: workout.startDate,
                                         durationSeconds: Int(workout.duration), exercises: [], kind: workoutKind)
            session.healthKitID = workout.uuid
            session.importedFromHealth = true
            apply(workout, to: session)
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

    private static func kind(of workout: HKWorkout) -> WorkoutKind {
        WorkoutKind(activity: workout.workoutActivityType,
                    indoor: workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool)
    }

    private static func source(of workout: HKWorkout) -> WorkoutDataSource {
        let product = workout.sourceRevision.productType ?? ""
        if product.hasPrefix("Watch") { return .appleWatch }
        if product.hasPrefix("iPhone") { return .iPhone }
        return .health
    }

    /// Copies what Health recorded for a workout. Calories from Health are measured, not estimated.
    private static func apply(_ workout: HKWorkout, to session: WorkoutSession) {
        if let type = session.kind.distanceType,
           let meters = workout.statistics(for: type)?.sumQuantity()?.doubleValue(for: .meter()), meters > 0 {
            session.distanceMeters = meters
        }
        if let kcal = workout.statistics(for: energyType)?.sumQuantity()?.doubleValue(for: .kilocalorie()), kcal > 0 {
            session.activeCalories = kcal
            session.caloriesEstimated = false
        }
        let heartRate = workout.statistics(for: heartRateType)
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        session.avgHeartRate = heartRate?.averageQuantity()?.doubleValue(for: perMinute)
        session.maxHeartRate = heartRate?.maximumQuantity()?.doubleValue(for: perMinute)
        session.steps = workout.statistics(for: stepType)?.sumQuantity()?.doubleValue(for: .count())
        session.flightsClimbed = workout.statistics(for: flightsType)?.sumQuantity()?.doubleValue(for: .count())
        session.swimStrokes = workout.statistics(for: strokeType)?.sumQuantity()?.doubleValue(for: .count())
        let power = session.kind.category == .cardio && session.kind.distanceType == HKQuantityType(.distanceCycling)
            ? cyclingPowerType : runningPowerType
        session.avgPowerWatts = workout.statistics(for: power)?.averageQuantity()?.doubleValue(for: .watt())
        session.strideLengthMeters = workout.statistics(for: strideType)?.averageQuantity()?.doubleValue(for: .meter())
        session.groundContactMs = workout.statistics(for: contactType)?.averageQuantity()?.doubleValue(for: .secondUnit(with: .milli))
        session.verticalOscillationCm = workout.statistics(for: oscillationType)?.averageQuantity()?
            .doubleValue(for: .meterUnit(with: .centi))
        let laps = workout.workoutEvents?.filter { $0.type == .lap }.count ?? 0
        if laps > 0 { session.swimLaps = laps }
        if let climb = workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity {
            session.elevationGainMeters = climb.doubleValue(for: .meter())
        }
        session.dataSource = source(of: workout)
    }

    // MARK: Reading measured data

    /// Distance, calories and heart rate other sources (Apple Watch, iPhone) recorded in a time window.
    /// IronLog's own samples are left out, so its estimate never comes back as a measurement.
    static func measured(kind: WorkoutKind, start: Date, end: Date) async -> Measured {
        let notOurs = NSCompoundPredicate(notPredicateWithSubpredicate:
            HKQuery.predicateForObjects(from: [HKSource.default()]))
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end), notOurs
        ])
        func statistics(_ type: HKQuantityType, _ options: HKStatisticsOptions) async -> HKStatistics? {
            let query = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: predicate),
                                                    options: options)
            return try? await query.result(for: store)
        }

        var result = Measured()
        if let type = kind.distanceType {
            result.distanceMeters = await statistics(type, .cumulativeSum)?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
        }
        result.calories = await statistics(energyType, .cumulativeSum)?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
        let heartRate = await statistics(heartRateType, [.discreteAverage, .discreteMax])
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        result.avgHeartRate = heartRate?.averageQuantity()?.doubleValue(for: perMinute)
        result.maxHeartRate = heartRate?.maximumQuantity()?.doubleValue(for: perMinute)
        result.steps = await statistics(stepType, .cumulativeSum)?.sumQuantity()?.doubleValue(for: .count())
        result.flights = await statistics(flightsType, .cumulativeSum)?.sumQuantity()?.doubleValue(for: .count())
        result.strokes = await statistics(strokeType, .cumulativeSum)?.sumQuantity()?.doubleValue(for: .count())
        let powerType = kind.distanceType == HKQuantityType(.distanceCycling) ? cyclingPowerType : runningPowerType
        result.strideLength = await statistics(strideType, .discreteAverage)?.averageQuantity()?.doubleValue(for: .meter())
        result.groundContact = await statistics(contactType, .discreteAverage)?.averageQuantity()?
            .doubleValue(for: .secondUnit(with: .milli))
        result.verticalOscillation = await statistics(oscillationType, .discreteAverage)?.averageQuantity()?
            .doubleValue(for: .meterUnit(with: .centi))
        result.avgPower = await statistics(powerType, .discreteAverage)?.averageQuantity()?.doubleValue(for: .watt())
        return result
    }

    /// Seconds in each of the five heart-rate zones (50-60%, 60-70%, 70-80%, 80-90%, 90%+ of max).
    /// Max is 220 minus age when Health has a birth date, otherwise the highest rate seen in the workout.
    static func heartZones(start: Date, end: Date, observedMax: Double?) async -> [Int]? {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: heartRateType, predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)], limit: HKObjectQueryNoLimit
        )
        guard let samples = try? await query.result(for: store), samples.count > 1 else { return nil }
        let perMinute = HKUnit.count().unitDivided(by: .minute())

        var maxRate = observedMax ?? 0
        if let birth = try? store.dateOfBirthComponents(), let year = birth.year {
            maxRate = Double(220 - (DateKey.calendar.component(.year, from: .now) - year))
        }
        guard maxRate > 0 else { return nil }

        var zones = [Double](repeating: 0, count: 5)
        for (index, sample) in samples.enumerated() {
            let next = index + 1 < samples.count ? samples[index + 1].startDate : end
            // Gaps over 30 seconds usually mean the sensor dropped out, so they aren't counted.
            let seconds = min(max(next.timeIntervalSince(sample.startDate), 0), 30)
            let share = sample.quantity.doubleValue(for: perMinute) / maxRate
            guard share >= 0.5 else { continue }
            zones[min(4, Int((share - 0.5) / 0.1))] += seconds
        }
        return zones.reduce(0, +) > 0 ? zones.map { Int($0.rounded()) } : nil
    }

    /// Fills in a workout's distance, calories and heart rate from Health.
    /// Returns `true` if Health had anything to add.
    @discardableResult
    static func refresh(_ session: WorkoutSession, context: ModelContext) async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        if let id = session.healthKitID {
            let query = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))],
                                                sortDescriptors: [], limit: 1)
            guard let workout = try? await query.result(for: store).first else { return false }
            apply(workout, to: session)
            session.heartZoneSeconds = await heartZones(start: workout.startDate, end: workout.endDate,
                                                        observedMax: session.maxHeartRate)
            if !session.hasDistance {
                // Some workouts keep their distance as separate samples instead of on the workout.
                let end = workout.endDate
                let found = await measured(kind: session.kind, start: workout.startDate, end: end)
                if found.distanceMeters > 0 {
                    session.distanceMeters = found.distanceMeters
                    session.dataSource = source(of: workout)
                }
            }
            try? context.save()
            return true
        }

        let end = session.date.addingTimeInterval(Double(max(1, session.durationSeconds)))
        let measured = await measured(kind: session.kind, start: session.date, end: end)
        var changed = false
        if measured.distanceMeters > 0 {
            session.distanceMeters = measured.distanceMeters
            session.dataSource = .health
            changed = true
        }
        if measured.calories > 0 {
            session.activeCalories = measured.calories
            session.caloriesEstimated = false
            changed = true
        }
        if let average = measured.avgHeartRate {
            session.avgHeartRate = average
            session.maxHeartRate = measured.maxHeartRate
            changed = true
        }
        // Window readings only; Health may include the phone's own counting during the workout.
        if let steps = measured.steps, steps > 0 { session.steps = steps; changed = true }
        if let flights = measured.flights, flights > 0 { session.flightsClimbed = flights; changed = true }
        if let strokes = measured.strokes, strokes > 0 { session.swimStrokes = strokes; changed = true }
        if let power = measured.avgPower, power > 0 { session.avgPowerWatts = power; changed = true }
        if measured.avgHeartRate != nil,
           let zones = await heartZones(start: session.date, end: end, observedMax: measured.maxHeartRate) {
            session.heartZoneSeconds = zones
            changed = true
        }
        if let stride = measured.strideLength, stride > 0 { session.strideLengthMeters = stride; changed = true }
        if let contact = measured.groundContact, contact > 0 { session.groundContactMs = contact; changed = true }
        if let bounce = measured.verticalOscillation, bounce > 0 { session.verticalOscillationCm = bounce; changed = true }
        if changed { try? context.save() }
        return changed
    }

    /// Fires when Health receives new workouts, distance, energy or heart rate, for example when the
    /// Watch syncs. Only runs while the stream is being consumed, so it never reads in the background.
    static func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let types: [HKSampleType] = [workoutType, energyType, heartRateType] + distanceTypes + extraTypes
            let queries = types.map { type in
                HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                    if error == nil { continuation.yield() }
                    completion()
                }
            }
            queries.forEach { store.execute($0) }
            continuation.onTermination = { _ in queries.forEach { store.stop($0) } }
        }
    }

    // MARK: Saving

    /// Finds a workout another source (usually the Watch) recorded for the same time, so IronLog
    /// links to it instead of adding a duplicate. A bare import of that workout is merged into it.
    private static func overlappingWorkout(start: Date, end: Date, context: ModelContext) async -> HKWorkout? {
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let workouts = try? await query.result(for: store),
              let sessions = try? context.fetch(FetchDescriptor<WorkoutSession>()) else { return nil }
        let claimed = Dictionary(sessions.compactMap { session in session.healthKitID.map { ($0, session) } },
                                 uniquingKeysWith: { first, _ in first })
        let ownDuration = end.timeIntervalSince(start)

        for workout in workouts where workout.sourceRevision.source != HKSource.default() {
            let overlap = min(end, workout.endDate).timeIntervalSince(max(start, workout.startDate))
            guard overlap >= 0.5 * min(ownDuration, workout.duration) else { continue }
            if let owner = claimed[workout.uuid] {
                guard owner.importedFromHealth, owner.totalSets == 0 else { continue }
                context.delete(owner)
            }
            return workout
        }
        return nil
    }

    private static func save(_ session: WorkoutSession, bodyWeight: Double?, context: ModelContext) async throws {
        let start = session.date
        let seconds = max(1, session.durationSeconds)
        let end = start.addingTimeInterval(Double(seconds))
        let kind = session.kind

        if let existing = await overlappingWorkout(start: start, end: end, context: context) {
            session.healthKitID = existing.uuid
            apply(existing, to: session)
            return
        }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = kind.activityType
        configuration.locationType = kind.isIndoor ? .indoor : .outdoor
        if kind == .swimming { configuration.swimmingLocationType = .pool }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())

        try await builder.beginCollection(at: start)
        var samples: [HKSample] = []
        if let bodyWeight {
            let calories = estimatedActiveCalories(bodyWeight: bodyWeight, durationSeconds: seconds,
                                                   met: kind.met(speedKmh: session.speedKmh))
            session.activeCalories = calories
            session.caloriesEstimated = true
            if store.authorizationStatus(for: energyType) == .sharingAuthorized {
                samples.append(HKQuantitySample(
                    type: energyType, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: calories),
                    start: start, end: end,
                    metadata: syncMetadata("\(session.id.uuidString)-energy")
                ))
            }
        }
        if let meters = session.distanceMeters, meters > 0, let type = kind.distanceType,
           store.authorizationStatus(for: type) == .sharingAuthorized {
            samples.append(HKQuantitySample(
                type: type, quantity: HKQuantity(unit: .meter(), doubleValue: meters),
                start: start, end: end,
                metadata: syncMetadata("\(session.id.uuidString)-distance")
            ))
        }
        if !samples.isEmpty { try await builder.addSamples(samples) }

        var metadata = syncMetadata(session.id.uuidString)
        metadata[HKMetadataKeyWorkoutBrandName] = session.title
        metadata[HKMetadataKeyIndoorWorkout] = kind.isIndoor
        try await builder.addMetadata(metadata)
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }

    /// A stable identifier makes Health replace a re-sent sample instead of duplicating it.
    private static func syncMetadata(_ identifier: String) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: identifier, HKMetadataKeySyncVersion: 1]
    }
}
