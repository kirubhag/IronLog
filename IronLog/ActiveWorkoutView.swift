import SwiftData
import SwiftUI

private enum SetField: Hashable {
    case weight(UUID)
    case reps(UUID)
}

struct ActiveWorkoutView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var store: WorkoutStore
    @EnvironmentObject private var toast: ToastCenter
    @Environment(\.modelContext) private var context
    @Binding var tab: AppTab

    @FocusState private var focus: SetField?
    @State private var addingExercise = false
    @State private var confirmingFinish = false
    @State private var confirmingDiscard = false

    var body: some View {
        Group {
            if let workout = store.active {
                session(workout)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg.ignoresSafeArea())
        .sheet(isPresented: $addingExercise) {
            ExercisePickerSheet { store.add($0, context: context) }
        }
        .alert("Finish workout?", isPresented: $confirmingFinish) {
            Button("Finish") { finish() }
            Button("Keep Going", role: .cancel) {}
        } message: {
            Text("Sets that aren't checked off won't be saved.")
        }
        .alert("Discard workout?", isPresented: $confirmingDiscard) {
            Button("Discard", role: .destructive) { store.discard() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Nothing from this session will be saved.")
        }
    }

    private func session(_ workout: ActiveWorkout) -> some View {
        VStack(spacing: 0) {
            header(workout)
            if let end = store.restEndsAt { restBanner(end) }
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(workout.exercises) { exercise in card(for: exercise) }
                    Button { addingExercise = true } label: {
                        Label("Add Exercise", systemImage: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.accent2)
                            .frame(maxWidth: .infinity)
                            .card()
                    }
                    Button("Discard Workout") { confirmingDiscard = true }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.danger)
                        .padding(.vertical, 8)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom) {
            if focus != nil { bumpToolbar }
        }
    }

    private func header(_ workout: ActiveWorkout) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.title)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    TimelineView(.periodic(from: workout.startedAt, by: 1)) { timeline in
                        Text(clockText(Int(timeline.date.timeIntervalSince(workout.startedAt))))
                            .monospacedDigit()
                            .foregroundStyle(theme.accent)
                    }
                    Text("• \(workout.doneSets)/\(workout.totalSets) sets")
                        .foregroundStyle(theme.secondary)
                }
                .font(.system(size: 13, weight: .semibold))
            }
            Spacer()
            Button("Finish") {
                focus = nil
                if workout.doneSets == 0 {
                    toast.show("Check off at least one set first")
                } else if workout.doneSets < workout.totalSets {
                    confirmingFinish = true
                } else {
                    finish()
                }
            }
            .buttonStyle(PillButtonStyle(foreground: theme.onAccent, background: theme.accent))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func restBanner(_ end: Date) -> some View {
        HStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                Text("Resting: \(clockText(Int(end.timeIntervalSince(timeline.date).rounded(.up))))")
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.accent)
            }
            Spacer()
            Button("-15s") { store.adjustRest(by: -15) }
                .buttonStyle(PillButtonStyle(foreground: theme.text, background: theme.elevated))
            Button("+15s") { store.adjustRest(by: 15) }
                .buttonStyle(PillButtonStyle(foreground: theme.text, background: theme.elevated))
            Button("Skip") { store.skipRest() }
                .buttonStyle(PillButtonStyle(foreground: .danger, background: .danger.opacity(0.18)))
        }
        .padding(.leading, 12)
        .padding(6)
        .background(theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.accent.opacity(0.3)))
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    // MARK: Exercise card

    private func card(for exercise: ActiveExercise) -> some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(exercise.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.text)
                    Text("\(exercise.muscleGroup) · \(exercise.equipment)")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondary)
                }
                Spacer()
                Button("+ Set") { store.addSet(to: exercise.id) }
                    .buttonStyle(PillButtonStyle(foreground: theme.accent2, background: theme.elevated))
            }
            HStack(spacing: 8) {
                Text("#").frame(width: 20)
                Text("PREVIOUS").frame(maxWidth: .infinity, alignment: .leading)
                Text(theme.unit.rawValue.uppercased()).frame(width: 72)
                Text("REPS").frame(width: 56)
                Text("DONE").frame(width: 38)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(theme.secondary)
            .padding(.horizontal, 6)

            ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                row(index: index, set: set, exerciseID: exercise.id)
            }
        }
        .card(padding: 12)
    }

    private func row(index: Int, set: ActiveSet, exerciseID: UUID) -> some View {
        let binding = setBinding(set, exerciseID: exerciseID)
        return HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.secondary)
                .frame(width: 20)
            Text(set.previous.map { "\(theme.unit.format(theme.unit.fromKg($0.weight)))\(theme.unit.rawValue) × \($0.reps)" } ?? "—")
                .font(.system(size: 12))
                .foregroundStyle(theme.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)

            NumberField(
                value: Binding(
                    get: { theme.unit.fromKg(binding.wrappedValue.weight) },
                    set: { binding.wrappedValue.weight = theme.unit.toKg($0) }
                ),
                format: theme.unit.format
            )
            .keyboardType(.decimalPad)
            .focused($focus, equals: .weight(set.id))
            .modifier(CellStyle(focused: focus == .weight(set.id)))
            .frame(width: 72)
            .accessibilityLabel("Set \(index + 1) weight")

            NumberField(
                value: Binding(
                    get: { Double(binding.wrappedValue.reps) },
                    set: { binding.wrappedValue.reps = Int(min($0, 999)) }
                ),
                format: { String(Int($0)) }
            )
            .keyboardType(.numberPad)
            .focused($focus, equals: .reps(set.id))
            .modifier(CellStyle(focused: focus == .reps(set.id)))
            .frame(width: 56)
            .accessibilityLabel("Set \(index + 1) reps")

            Button {
                binding.wrappedValue.done.toggle()
                Haptics.tap(theme.haptics)
                if binding.wrappedValue.done { store.startRest(seconds: theme.restSeconds) }
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(set.done ? theme.onAccent : theme.secondary)
                    .frame(width: 38, height: 34)
                    .background(set.done ? theme.accent : theme.card, in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Set \(index + 1) done")
            .accessibilityAddTraits(set.done ? .isSelected : [])
        }
        .padding(6)
        .background(set.done ? theme.accent.opacity(0.12) : theme.elevated.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 12))
        .contextMenu {
            Button("Delete Set", systemImage: "trash", role: .destructive) {
                store.removeSet(set.id, from: exerciseID)
            }
        }
    }

    private struct CellStyle: ViewModifier {
        @EnvironmentObject private var theme: ThemeManager
        let focused: Bool

        func body(content: Content) -> some View {
            content
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(theme.text)
                .frame(height: 34)
                .background(theme.card, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(focused ? theme.accent : .clear, lineWidth: 1.5))
        }
    }

    private var bumpToolbar: some View {
        HStack(spacing: 6) {
            if case .weight(let id) = focus {
                ForEach([-2.5, 2.5, 5], id: \.self) { delta in
                    Button((delta > 0 ? "+" : "") + theme.unit.format(delta)) {
                        store.bumpWeight(of: id, by: delta, unit: theme.unit)
                        Haptics.tap(theme.haptics)
                    }
                    .buttonStyle(PillButtonStyle(foreground: delta > 0 ? theme.accent : theme.text, background: theme.elevated))
                }
            }
            Spacer()
            Button("Done") { focus = nil }
                .buttonStyle(PillButtonStyle(foreground: .white, background: theme.accent2))
        }
        .card(padding: 8)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    // MARK: Actions

    /// Looks the set up by id so a binding stays valid when sets are added or removed.
    private func setBinding(_ set: ActiveSet, exerciseID: UUID) -> Binding<ActiveSet> {
        func path() -> (Int, Int)? {
            guard let e = store.active?.exercises.firstIndex(where: { $0.id == exerciseID }),
                  let s = store.active?.exercises[e].sets.firstIndex(where: { $0.id == set.id }) else { return nil }
            return (e, s)
        }
        return Binding(
            get: { path().flatMap { store.active?.exercises[$0.0].sets[$0.1] } ?? set },
            set: { value in
                if let (e, s) = path() { store.active?.exercises[e].sets[s] = value }
            }
        )
    }

    private func finish() {
        do {
            guard let session = try store.finish(context: context, syncToHealth: theme.healthKit) else {
                toast.show("Completed sets need at least 1 rep")
                return
            }
            Haptics.success(theme.haptics)
            toast.show(session.hasPR ? "Workout saved — new PR!" : "Workout saved")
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

// MARK: - Exercise picker

private struct ExercisePickerSheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    let onPick: (Exercise) -> Void

    private var filtered: [Exercise] {
        search.isEmpty ? exercises : exercises.filter {
            $0.name.localizedCaseInsensitiveContains(search) || $0.muscleGroup.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { exercise in
                Button {
                    onPick(exercise)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exercise.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text)
                        Text("\(exercise.muscleGroup) · \(exercise.equipment)")
                            .font(.system(size: 12)).foregroundStyle(theme.secondary)
                    }
                }
                .listRowBackground(theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg.ignoresSafeArea())
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
            .navigationTitle("Add Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
