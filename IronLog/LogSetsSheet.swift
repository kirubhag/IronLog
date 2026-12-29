import SwiftData
import SwiftUI

/// Adds exercises and sets to a workout imported from Apple Health, which doesn't store them.
struct LogSetsSheet: View {
    private struct DraftSet: Identifiable {
        let id = UUID()
        /// Kilograms
        var weight: Double
        var reps: Double
    }

    private struct DraftExercise: Identifiable {
        let id = UUID()
        let name: String
        let muscleGroup: String
        var sets: [DraftSet]
    }

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var toast: ToastCenter
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var library: [Exercise]
    @State private var drafts: [DraftExercise]

    let session: WorkoutSession

    init(session: WorkoutSession) {
        self.session = session
        _drafts = State(initialValue: session.exercises.map { exercise in
            DraftExercise(name: exercise.name, muscleGroup: exercise.muscleGroup,
                          sets: exercise.sets.map { DraftSet(weight: $0.weight, reps: Double($0.reps)) })
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach($drafts) { $exercise in
                    Section(exercise.name) {
                        ForEach($exercise.sets) { $set in
                            row($set)
                        }
                        .onDelete { exercise.sets.remove(atOffsets: $0) }
                        Button("Add Set") {
                            let last = exercise.sets.last
                            exercise.sets.append(DraftSet(weight: last?.weight ?? 20, reps: last?.reps ?? 10))
                        }
                    }
                }
                Menu("Add Exercise") {
                    ForEach(library.filter { item in !drafts.contains { $0.name == item.name } }) { item in
                        Button(item.name) {
                            let weight: Double = item.equipment == "Bodyweight" ? 0 : 20
                            drafts.append(DraftExercise(name: item.name, muscleGroup: item.muscleGroup,
                                                        sets: [DraftSet(weight: weight, reps: 10)]))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(session.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .tint(theme.accent)
    }

    private func row(_ set: Binding<DraftSet>) -> some View {
        let unit = theme.unit
        let weight = Binding(get: { unit.fromKg(set.wrappedValue.weight) },
                             set: { set.wrappedValue.weight = unit.toKg($0) })
        return HStack {
            NumberField(value: weight, format: unit.format)
                .keyboardType(.decimalPad)
                .accessibilityLabel("Weight")
            Text(unit.rawValue).foregroundStyle(theme.secondary)
            NumberField(value: set.reps, format: { String(Int($0)) })
                .keyboardType(.numberPad)
                .accessibilityLabel("Reps")
            Text("reps").foregroundStyle(theme.secondary)
        }
    }

    private func save() {
        let logs = drafts.compactMap { draft -> LoggedExercise? in
            let sets = draft.sets.filter { $0.reps >= 1 }
                .map { LoggedSet(weight: $0.weight, reps: Int($0.reps)) }
            guard !sets.isEmpty else { return nil }
            return LoggedExercise(name: draft.name, muscleGroup: draft.muscleGroup, sets: sets)
        }
        do {
            if try WorkoutStore.recordPRs(logs, context: context) { session.hasPR = true }
            session.replaceExercises(logs)
            try context.save()
            toast.show("Sets saved.")
            dismiss()
        } catch {
            context.rollback()
            toast.show("Couldn't save the sets. Try again.")
        }
    }
}
