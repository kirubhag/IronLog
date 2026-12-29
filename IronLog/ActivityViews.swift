import HealthKit
import SwiftData
import SwiftUI

// MARK: - Activity picker

/// Choose what to record, grouped by category.
struct ActivityPickerSheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @Environment(\.dismiss) private var dismiss
    let onPick: (WorkoutKind) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(WorkoutCategory.allCases.filter { $0 != .other }) { category in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Circle().fill(category.color).frame(width: 10, height: 10)
                                Text(category.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(theme.secondary)
                            }
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(category.kinds) { kind in kindCard(kind) }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("Start Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func kindCard(_ kind: WorkoutKind) -> some View {
        Button {
            onPick(kind)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                KindIcon(kind: kind, size: 38)
                Text(kind.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
            }
            .card(padding: 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start \(kind.name)")
    }
}

/// The workout's symbol on a chip in its category colour.
struct KindIcon: View {
    let kind: WorkoutKind
    var size: CGFloat = 34

    var body: some View {
        let color = kind.category.color
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

// MARK: - Timer for non-strength activities

struct ActivityTimerView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var store: WorkoutStore
    @EnvironmentObject private var toast: ToastCenter
    @EnvironmentObject private var tracker: PhoneTracker
    @AppStorage("phoneTracking") private var phoneTracking = true
    @Environment(\.modelContext) private var context
    @Binding var tab: AppTab

    @State private var distanceText = ""
    @State private var live: HealthKitManager.Measured?
    @State private var liveUpdatedAt: Date?
    @State private var confirmingDiscard = false

    var body: some View {
        Group {
            if let workout = store.active { content(workout) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg.ignoresSafeArea())
        .alert("Discard workout?", isPresented: $confirmingDiscard) {
            Button("Discard", role: .destructive) { store.discard() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Nothing from this session will be saved.")
        }
        .onAppear {
            if let meters = store.active?.distanceMeters, distanceText.isEmpty {
                distanceText = theme.unit.distance(fromMeters: meters).formatted(.number.precision(.fractionLength(0...2)))
            }
        }
        // Follows what the Watch or iPhone records while this screen is open.
        .task(id: theme.healthKit) {
            guard theme.healthKit, let workout = store.active else { return }
            await refreshLive(workout)
            for await _ in HealthKitManager.changes() { await refreshLive(workout) }
        }
    }

    private func content(_ workout: ActiveWorkout) -> some View {
        let kind = workout.workoutKind
        return ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ACTIVE SESSION")
                            .font(.system(size: 11, weight: .semibold))
                            .kerning(0.6)
                            .foregroundStyle(theme.secondary)
                        Text(workout.title)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(theme.text)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ZStack {
                        Circle().stroke(kind.category.color.opacity(0.18), lineWidth: 12)
                        Circle().stroke(kind.category.color, lineWidth: 12)
                        VStack(spacing: 2) {
                            Text("ELAPSED TIME")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.secondary)
                            TimelineView(.periodic(from: workout.startedAt, by: 1)) { timeline in
                                Text(clockText(Int(timeline.date.timeIntervalSince(workout.startedAt))))
                                    .font(.system(size: 34, weight: .heavy))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.text)
                            }
                        }
                    }
                    .frame(width: 200, height: 200)

                    Label(kind.category.name, systemImage: kind.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(kind.category.color)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(kind.category.color.opacity(0.14), in: Capsule())

                    if PhoneTracker.mode(for: kind) != nil { trackingCard(workout) }
                    if kind.tracksDistance && !tracker.isRunning { distanceField }

                    Button("Finish") { finish() }.buttonStyle(PrimaryButtonStyle())
                    Button("Discard") { confirmingDiscard = true }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.danger)
                }
                .card(padding: 18)

                healthNote(kind: kind)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func trackingCard(_ workout: ActiveWorkout) -> some View {
        let kind = workout.workoutKind
        let meters = workout.distanceMeters ?? 0
        let method = PhoneTracker.mode(for: kind) == .gps ? "GPS" : "motion sensor"
        return VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $phoneTracking) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Track with iPhone").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text)
                    Text("Uses the \(method). Keep the phone with you.")
                        .font(.system(size: 12)).foregroundStyle(theme.secondary)
                }
            }
            .tint(theme.accent2)
            if phoneTracking {
                if let problem = tracker.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.warning)
                } else {
                    TimelineView(.periodic(from: workout.startedAt, by: 1)) { timeline in
                        let seconds = timeline.date.timeIntervalSince(workout.startedAt)
                        let distance = theme.unit.distance(fromMeters: meters)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(distance.formatted(.number.precision(.fractionLength(2))) + " " + theme.unit.distanceLabel)
                                    .font(.system(size: 22, weight: .heavy))
                                    .foregroundStyle(theme.text)
                                Text("From iPhone").font(.system(size: 11)).foregroundStyle(theme.secondary)
                            }
                            Spacer()
                            if distance > 0.05 {
                                let pace = Int(seconds / distance)
                                Text(String(format: "%d:%02d /%@", pace / 60, pace % 60, theme.unit.distanceLabel))
                                    .font(.system(size: 17, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.text)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var distanceField: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Distance (optional)")
            HStack {
                TextField("0", text: $distanceText)
                    .keyboardType(.decimalPad)
                    .onChange(of: distanceText) { _, text in
                        let value = Double(text.replacingOccurrences(of: ",", with: "."))
                        store.setDistance(meters: value.map { theme.unit.meters(from: $0) })
                    }
                Text(theme.unit.distanceLabel).foregroundStyle(theme.secondary)
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(theme.text)
            .fieldStyle()
        }
    }

    @ViewBuilder private func healthNote(kind: WorkoutKind) -> some View {
        if !theme.healthKit {
            note("applewatch", "Turn on Apple Health sync in Profile to add distance and calories after you finish.")
        } else if let live, live.distanceMeters > 0 || live.calories > 0 {
            VStack(alignment: .leading, spacing: 6) {
                Text("FROM APPLE HEALTH")
                    .font(.system(size: 11, weight: .semibold))
                    .kerning(0.6)
                    .foregroundStyle(theme.secondary)
                HStack(spacing: 14) {
                    if live.distanceMeters > 0 {
                        stat(theme.unit.distance(fromMeters: live.distanceMeters)
                            .formatted(.number.precision(.fractionLength(0...2))) + " " + theme.unit.distanceLabel)
                    }
                    if live.calories > 0 { stat("\(Int(live.calories.rounded())) kcal") }
                    if let bpm = live.avgHeartRate { stat("\(Int(bpm.rounded())) bpm") }
                }
                Text("Syncing from Apple Watch" + (liveUpdatedAt.map { " · updated \($0.formatted(date: .omitted, time: .shortened))" } ?? ""))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        } else {
            note("applewatch", "Apple Watch data will be added after you finish. It can take a few minutes to arrive.")
        }
    }

    private func stat(_ text: String) -> some View {
        Text(text).font(.system(size: 17, weight: .bold)).foregroundStyle(theme.text)
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(theme.secondary)
                .frame(width: 36, height: 36)
                .background(theme.elevated, in: Circle())
            Text(text).font(.system(size: 13)).foregroundStyle(theme.secondary)
            Spacer(minLength: 0)
        }
        .card()
    }

    private func refreshLive(_ workout: ActiveWorkout) async {
        live = await HealthKitManager.measured(kind: workout.workoutKind, start: workout.startedAt, end: .now)
        liveUpdatedAt = .now
    }

    private func finish() {
        do {
            guard let session = try store.finish(context: context, syncToHealth: theme.healthKit) else { return }
            Haptics.success(theme.haptics)
            store.summary = session
            tab = .progress
            if theme.healthKit {
                Task {
                    if await !HealthKitManager.sync(context) {
                        toast.show("Saved here. Apple Health will retry later.")
                    }
                }
            }
        } catch {
            toast.show("Couldn't save the workout. Try again.")
        }
    }
}

// MARK: - Summary

struct WorkoutSummarySheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let session: WorkoutSession

    @State private var lastUpdate: Date?
    @State private var addingDistance = false
    @State private var distanceText = ""

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        let kind = session.kind
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        KindIcon(kind: kind, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.title).font(.system(size: 24, weight: .bold)).foregroundStyle(theme.text)
                            Text("\(session.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))) · \(kind.category.name)")
                                .font(.system(size: 13))
                                .foregroundStyle(theme.secondary)
                        }
                    }
                    LazyVGrid(columns: columns, spacing: 10) { stats(kind) }
                    if let zones = session.heartZoneSeconds { zonesCard(zones) }
                    if kind.tracksDistance && !session.hasDistance { noDataCard }
                    if theme.healthKit { syncFooter }
                }
                .padding(16)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .alert("Add distance", isPresented: $addingDistance) {
                TextField("0", text: $distanceText).keyboardType(.decimalPad)
                Button("Save", action: saveDistance)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("In \(theme.unit.distanceLabel)")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        // Reads Health again whenever the Watch syncs new data while this sheet is open.
        .task {
            guard theme.healthKit else { return }
            await HealthKitManager.refresh(session, context: context)
            lastUpdate = .now
            for await _ in HealthKitManager.changes() {
                await HealthKitManager.refresh(session, context: context)
                lastUpdate = .now
            }
        }
    }

    @ViewBuilder private func stats(_ kind: WorkoutKind) -> some View {
        statCard("clock.fill", "Duration", clockText(session.durationSeconds), color: .blue)
        if kind.tracksDistance {
            statCard("mappin.circle.fill", "Distance", session.distanceText(theme.unit) ?? "—",
                     note: session.hasDistance ? session.dataSource?.label : nil, color: .green)
            if kind.category == .cardio && kind.distanceType == HKQuantityType(.distanceCycling) {
                statCard("speedometer", "Avg Speed", session.speedText(theme.unit) ?? "—", color: .purple)
            } else {
                statCard("speedometer", "Avg Pace", session.paceText(theme.unit) ?? "—", color: .purple)
            }
        } else if kind.isStrength {
            statCard("scalemass.fill", "Volume", theme.unit.volumeLabel(session.totalVolume), color: .orange)
            statCard("number", "Sets", "\(session.totalSets)", color: .purple)
        }
        statCard("flame.fill", "Active Calories", session.caloriesText ?? "—", note: calorieNote, estimated: session.caloriesEstimated,
                 color: .orange)
        if let average = session.avgHeartRate {
            statCard("heart.fill", "Avg Heart Rate", "\(Int(average.rounded())) bpm", color: .red)
        }
        if let maximum = session.maxHeartRate {
            statCard("heart.text.square.fill", "Max Heart Rate", "\(Int(maximum.rounded())) bpm", color: .red)
        }
        if let steps = session.steps, steps > 0 {
            statCard("shoeprints.fill", "Steps", Int(steps.rounded()).formatted(), color: .teal)
            if session.durationSeconds >= 60 {
                statCard("metronome.fill", "Cadence", "\(Int((steps / (Double(session.durationSeconds) / 60)).rounded())) spm", color: .teal)
            }
        }
        if let elevation = session.elevationGainMeters, elevation > 0 {
            statCard("mountain.2.fill", "Elevation Gain", "\(Int(elevation.rounded())) m", color: .brown)
        }
        if let flights = session.flightsClimbed, flights > 0 {
            statCard("figure.stairs", "Flights Climbed", "\(Int(flights.rounded()))", color: .brown)
        }
        if let strokes = session.swimStrokes, strokes > 0 {
            statCard("figure.pool.swim", "Strokes", Int(strokes.rounded()).formatted(), color: .cyan)
        }
        if let stride = session.strideLengthMeters, stride > 0 {
            statCard("ruler.fill", "Stride Length", stride.formatted(.number.precision(.fractionLength(2))) + " m", color: .teal)
        }
        if let contact = session.groundContactMs, contact > 0 {
            statCard("timer", "Ground Contact", "\(Int(contact.rounded())) ms", color: .teal)
        }
        if let bounce = session.verticalOscillationCm, bounce > 0 {
            statCard("arrow.up.and.down", "Vertical Oscillation",
                     bounce.formatted(.number.precision(.fractionLength(1))) + " cm", color: .teal)
        }
        if let laps = session.swimLaps, laps > 0 {
            statCard("arrow.left.arrow.right", "Laps", "\(laps)", color: .cyan)
        }
        if let power = session.avgPowerWatts, power > 0 {
            statCard("bolt.fill", "Avg Power", "\(Int(power.rounded())) W", color: .yellow)
        }
    }

    private func zonesCard(_ zones: [Int]) -> some View {
        let total = max(1, zones.reduce(0, +))
        let colors: [Color] = [.blue, .green, .yellow, .orange, .red]
        return VStack(alignment: .leading, spacing: 10) {
            Text("Heart Rate Zones")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.secondary)
            ForEach(0..<5, id: \.self) { index in
                HStack(spacing: 10) {
                    Text("Zone \(index + 1)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .frame(width: 50, alignment: .leading)
                    GeometryReader { proxy in
                        Capsule().fill(colors[index])
                            .frame(width: max(4, proxy.size.width * Double(zones[index]) / Double(total)))
                    }
                    .frame(height: 8)
                    Text(clockText(zones[index]))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(theme.secondary)
                        .frame(width: 52, alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var calorieNote: String? {
        guard session.activeCalories != nil, !session.caloriesEstimated else { return nil }
        return session.dataSource?.label
    }

    private func statCard(_ symbol: String, _ title: String, _ value: String, note: String? = nil,
                          estimated: Bool = false, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 28, height: 28)
                    .background(color.opacity(0.16), in: Circle())
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.secondary)
            }
            Text(value)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(theme.text)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            if estimated {
                Text("Estimated")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.warning)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.warning.opacity(0.16), in: Capsule())
            } else if let note {
                Text(note).font(.system(size: 11)).foregroundStyle(theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12)
    }

    private var noDataCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(theme.healthKit
                  ? "No Health data found yet. It can take a few minutes after a Watch workout. Check access in Settings › Health › Apps › IronLog."
                  : "Turn on Apple Health sync in Profile to read distance from your Watch or iPhone.",
                  systemImage: "info.circle")
                .font(.system(size: 13))
                .foregroundStyle(theme.secondary)
            Button {
                distanceText = ""
                addingDistance = true
            } label: {
                Label("Add distance", systemImage: "plus")
            }
            .buttonStyle(PillButtonStyle(foreground: .white, background: theme.accent2))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var syncFooter: some View {
        Text("Syncing from Apple Health" + (lastUpdate.map { " · updated \($0.formatted(date: .omitted, time: .shortened))" } ?? ""))
            .font(.system(size: 11))
            .foregroundStyle(theme.secondary)
            .frame(maxWidth: .infinity)
    }

    private func saveDistance() {
        guard let value = Double(distanceText.replacingOccurrences(of: ",", with: ".")), value > 0 else { return }
        session.distanceMeters = theme.unit.meters(from: value)
        session.dataSource = .manual
        try? context.save()
    }
}
