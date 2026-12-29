import SwiftData
import SwiftUI

struct TemplatesView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var workout: WorkoutStore
    @EnvironmentObject private var toast: ToastCenter
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutTemplate.createdAt) private var templates: [WorkoutTemplate]
    @Binding var tab: AppTab

    private enum Launch {
        case empty
        case template(WorkoutTemplate)
    }

    @State private var creating = false
    @State private var pickingActivity = false
    @State private var pendingDelete: WorkoutTemplate?

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Start Workout", subtitle: "\(templates.count) templates") {
                Button("+ New Routine") { creating = true }
                    .buttonStyle(PillButtonStyle(foreground: theme.onAccent, background: theme.accent))
                Button("Empty") { start(.empty) }
                    .buttonStyle(PillButtonStyle(foreground: theme.accent2, background: theme.card))
                    .accessibilityLabel("Start empty workout")
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    Button { pickingActivity = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "figure.run")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(theme.accent2)
                                .frame(width: 44, height: 44)
                                .background(theme.accent2.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Start Activity").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.text)
                                Text("Running, cycling, yoga and more").font(.system(size: 12)).foregroundStyle(theme.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(theme.secondary)
                        }
                        .card()
                    }
                    .buttonStyle(.plain)
                    ForEach(templates) { template in card(for: template) }
                    createCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(theme.bg.ignoresSafeArea())
        .sheet(isPresented: $creating) { CreateWorkoutSheet() }
        .sheet(isPresented: $pickingActivity) {
            ActivityPickerSheet { workout.startActivity($0) }
        }
        .alert("Delete routine?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { template in
            Button("Delete", role: .destructive) {
                context.delete(template)
                try? context.save()
                toast.show("Custom workout deleted")
            }
            Button("Cancel", role: .cancel) {}
        } message: { template in
            Text("“\(template.title)” will be removed. Your workout history is kept.")
        }
    }

    private func card(for template: WorkoutTemplate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: template.colorHex)).frame(width: 10, height: 10)
                        Text(template.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                    }
                    Text(template.muscles)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(template.tag)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(theme.elevated, in: RoundedRectangle(cornerRadius: 8))
                if template.isCustom {
                    Button { pendingDelete = template } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.danger)
                            .frame(width: 28, height: 26)
                            .background(Color.danger.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .accessibilityLabel("Delete \(template.title)")
                }
            }
            HStack {
                Text("\(template.exercises.count) exercises  •  \(template.duration) min")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondary)
                Spacer()
                Button("Start Workout") { start(.template(template)) }
                    .buttonStyle(PillButtonStyle(foreground: theme.onAccent, background: theme.accent))
            }
        }
        .card()
    }

    private var createCard: some View {
        Button { creating = true } label: {
            Label("Create Custom Workout", systemImage: "plus.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .contentShape(Rectangle())
                .overlay(
                    RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                        .strokeBorder(theme.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                )
        }
        .buttonStyle(.plain)
    }

    private func start(_ launch: Launch) {
        switch launch {
        case .empty: workout.startEmpty()
        case .template(let template): workout.start(template, context: context)
        }
        Haptics.tap(theme.haptics)
        tab = .workout
    }
}

// MARK: - Create custom workout

private struct CreateWorkoutSheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var toast: ToastCenter
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var library: [Exercise]

    @State private var name = ""
    @State private var tag = "Custom"
    @State private var duration = 45
    @State private var filter = ""
    @State private var quickName = ""
    @State private var selected: [TemplateExercise] = []
    @State private var errorText: String?

    private let tags = ["Push", "Pull", "Legs", "Upper", "Full Body", "Custom"]
    private let durations = [30, 45, 60, 75, 90]

    private var filtered: [Exercise] {
        guard !filter.isEmpty else { return library }
        return library.filter {
            $0.name.localizedCaseInsensitiveContains(filter) || $0.muscleGroup.localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 6) {
                        SectionLabel("Workout Name")
                        TextField("e.g., Arnold Split Day 1", text: $name).fieldStyle()
                    }
                    VStack(spacing: 6) {
                        SectionLabel("Tag / Focus")
                        FilterChips(options: tags, selection: $tag)
                    }
                    HStack {
                        Text("Estimated Duration").foregroundStyle(theme.text)
                        Spacer()
                        Picker("Estimated Duration", selection: $duration) {
                            ForEach(durations, id: \.self) { Text("\($0) min").tag($0) }
                        }
                        .labelsHidden()
                    }
                    .font(.system(size: 14, weight: .medium))
                    .padding(.leading, 14)
                    .padding(.vertical, 4)
                    .background(theme.elevated, in: RoundedRectangle(cornerRadius: 12))

                    if !selected.isEmpty { selectedSection }
                    quickAdd
                    checklist
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(theme.card.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let errorText {
                        Text(errorText).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.danger)
                    }
                    Button("Save Workout (\(selected.count) \(selected.count == 1 ? "Exercise" : "Exercises"))", action: save)
                        .buttonStyle(PrimaryButtonStyle())
                }
                .padding(16)
                .background(theme.card)
            }
            .navigationTitle("Create Custom Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var selectedSection: some View {
        VStack(spacing: 6) {
            SectionLabel("Selected (\(selected.count)) · Sets × Reps")
            ForEach($selected, id: \.name) { $item in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
                            Text(item.muscleGroup).font(.system(size: 11)).foregroundStyle(theme.secondary)
                        }
                        Spacer()
                        Button { selected.removeAll { $0.name == item.name } } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.danger)
                        }
                        .accessibilityLabel("Remove \(item.name)")
                    }
                    HStack(spacing: 16) {
                        Stepper("\(item.sets) sets", value: $item.sets, in: 1...12)
                        Stepper("\(item.reps) reps", value: $item.reps, in: 1...50)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.text)
                }
                .padding(12)
                .background(theme.elevated, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var quickAdd: some View {
        VStack(spacing: 6) {
            SectionLabel("Quick-Add New Exercise")
            HStack(spacing: 8) {
                TextField("e.g., Bulgarian Split Squat", text: $quickName)
                    .onSubmit(addQuickExercise)
                    .fieldStyle()
                Button("Add", action: addQuickExercise)
                    .buttonStyle(PillButtonStyle(foreground: .white, background: theme.accent2))
                    .disabled(quickName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var checklist: some View {
        VStack(spacing: 6) {
            SectionLabel("Pick from Library")
            TextField("Filter exercises...", text: $filter).autocorrectionDisabled().fieldStyle()
            ForEach(filtered) { exercise in
                let picked = selected.contains { $0.name == exercise.name }
                Button { toggle(exercise) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(exercise.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
                            Text("\(exercise.muscleGroup) · \(exercise.equipment)")
                                .font(.system(size: 11)).foregroundStyle(theme.secondary)
                        }
                        Spacer()
                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundStyle(picked ? theme.accent : theme.secondary.opacity(0.6))
                    }
                    .padding(12)
                    .background(picked ? theme.accent.opacity(0.12) : theme.elevated.opacity(0.6),
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(picked ? theme.accent.opacity(0.6) : theme.border))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }

    private func toggle(_ exercise: Exercise) {
        if selected.contains(where: { $0.name == exercise.name }) {
            selected.removeAll { $0.name == exercise.name }
        } else {
            selected.append(TemplateExercise(
                name: exercise.name, muscleGroup: exercise.muscleGroup, equipment: exercise.equipment,
                sets: 3, reps: 10, startWeight: exercise.equipment == "Bodyweight" ? 0 : 20
            ))
        }
    }

    private func addQuickExercise() {
        let trimmed = quickName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let exercise: Exercise
        if let existing = library.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            exercise = existing
        } else {
            exercise = Exercise(name: trimmed, muscleGroup: "Custom", equipment: "Bodyweight", isCustom: true)
            context.insert(exercise)
        }
        if !selected.contains(where: { $0.name == exercise.name }) { toggle(exercise) }
        quickName = ""
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { errorText = "Enter a workout name."; return }
        guard !selected.isEmpty else { errorText = "Pick at least 1 exercise."; return }

        var muscles: [String] = []
        for item in selected where !muscles.contains(item.muscleGroup) { muscles.append(item.muscleGroup) }
        context.insert(WorkoutTemplate(
            title: title, muscles: muscles.joined(separator: " · "), duration: duration,
            tag: tag, colorHex: "#30D158", isCustom: true, exercises: selected
        ))
        do {
            try context.save()
            toast.show("Saved “\(title)”")
            dismiss()
        } catch {
            context.rollback()
            errorText = "Couldn't save the workout. Try again."
        }
    }
}
