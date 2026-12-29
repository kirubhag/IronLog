import SwiftData
import SwiftUI

struct ExerciseLibraryView: View {
    @EnvironmentObject private var theme: ThemeManager
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @State private var muscle = "All"
    @State private var adding = false

    private var filtered: [Exercise] {
        exercises.filter { exercise in
            let matchesMuscle = muscle == "All" || exercise.muscleGroup == muscle
                || (muscle == "Custom" && exercise.isCustom)
            let matchesSearch = search.isEmpty
                || exercise.name.localizedCaseInsensitiveContains(search)
                || exercise.muscleGroup.localizedCaseInsensitiveContains(search)
            return matchesMuscle && matchesSearch
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            ScreenHeader(title: "Exercises", subtitle: "\(exercises.count) movements") {
                Button { adding = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(theme.onAccent)
                        .frame(width: 36, height: 36)
                        .background(theme.accent, in: Circle())
                }
                .accessibilityLabel("Add custom exercise")
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.secondary)
                TextField("Search exercises...", text: $search).autocorrectionDisabled()
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(theme.secondary)
                    }
                    .accessibilityLabel("Clear search")
                }
            }
            .fieldStyle()
            .padding(.horizontal, 16)

            FilterChips(options: ["All"] + MuscleGroup.all, selection: $muscle)
                .contentMargins(.horizontal, 16, for: .scrollContent)

            ScrollView {
                LazyVStack(spacing: 8) {
                    if filtered.isEmpty {
                        Text("No exercises found")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.secondary)
                            .padding(.top, 40)
                    }
                    ForEach(filtered) { exercise in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(exercise.name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(theme.text)
                                Text("\(exercise.muscleGroup) · \(exercise.equipment)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.secondary)
                            }
                            Spacer()
                            Text("PR \(exercise.prText(in: theme.unit))")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.accent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(theme.elevated, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .card()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(theme.bg.ignoresSafeArea())
        .sheet(isPresented: $adding) { AddExerciseSheet() }
    }
}

private struct AddExerciseSheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var toast: ToastCenter
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var exercises: [Exercise]

    @State private var name = ""
    @State private var muscle = "Chest"
    @State private var equipment = "Barbell"
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Custom Exercise")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(theme.text)
            TextField("Exercise name (e.g., Dips)", text: $name).fieldStyle()
            picker("Muscle Group", selection: $muscle, options: MuscleGroup.all)
            picker("Equipment", selection: $equipment, options: Equipment.all)
            if let errorText {
                Text(errorText).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.danger)
            }
            Button("Save Exercise", action: save).buttonStyle(PrimaryButtonStyle())
            Button("Cancel") { dismiss() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.card.ignoresSafeArea())
        .presentationDetents([.height(400)])
        .presentationDragIndicator(.visible)
    }

    private func picker(_ title: String, selection: Binding<String>, options: [String]) -> some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.text)
            Spacer()
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
        }
        .padding(.leading, 14)
        .padding(.vertical, 4)
        .background(theme.elevated, in: RoundedRectangle(cornerRadius: 12))
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { errorText = "Enter an exercise name."; return }
        guard !exercises.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
            errorText = "That exercise is already in your library."
            return
        }
        context.insert(Exercise(name: trimmed, muscleGroup: muscle, equipment: equipment, isCustom: true))
        do {
            try context.save()
            toast.show("Added “\(trimmed)” to library")
            dismiss()
        } catch {
            context.rollback()
            errorText = "Couldn't save the exercise. Try again."
        }
    }
}
