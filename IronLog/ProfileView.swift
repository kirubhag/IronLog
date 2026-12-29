import CoreTransferable
import PhotosUI
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ProfileView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var toast: ToastCenter
    @ObservedObject private var healthSync = HealthSyncStatus.shared
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \AttendanceEntry.dateKey, order: .reverse) private var attendance: [AttendanceEntry]
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Query(sort: \WorkoutTemplate.createdAt) private var templates: [WorkoutTemplate]
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmingSignOut = false
    @State private var editingProfile = false
    @State private var draftDisplayName = ""
    @State private var draftProfileImage: UIImage?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var bodyWeight: Double?

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Profile") { EmptyView() }
            ScrollView {
                VStack(spacing: 18) {
                    profileCard
                    themePicker
                    preferences
                    integrations
                    account
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(theme.bg.ignoresSafeArea())
        .sheet(isPresented: $editingProfile) {
            profileEditor
        }
        .alert("Sign out?", isPresented: $confirmingSignOut) {
            Button("Sign Out", role: .destructive) { auth.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your workouts stay on this iPhone.")
        }
    }

    // MARK: Header

    private var profileCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                profileAvatar(auth.profileImage, size: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(auth.displayName).font(.system(size: 18, weight: .bold)).foregroundStyle(theme.text)
                    Text(auth.accountDetail).font(.system(size: 13)).foregroundStyle(theme.secondary)
                    Label("Saved on this iPhone", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(theme.accent.opacity(0.15), in: Capsule())
                }
                .lineLimit(1)
                Button {
                    draftDisplayName = auth.displayName
                    draftProfileImage = auth.profileImage
                    selectedPhoto = nil
                    editingProfile = true
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                .buttonStyle(PillButtonStyle(foreground: theme.onAccent, background: theme.accent))
                .accessibilityLabel("Edit profile")
                Spacer(minLength: 0)
            }
            Divider().overlay(theme.border)
            HStack {
                stat("\(sessions.count)", "Workouts", theme.text)
                stat(theme.unit.fromKg(sessions.reduce(0) { $0 + $1.totalVolume })
                    .formatted(.number.notation(.compactName).precision(.fractionLength(0...1))),
                     "Total \(theme.unit.rawValue)", theme.text)
                stat("\(Streak.weeks(in: attendance)) wks", "Streak", .warning)
            }
        }
        .card(padding: 16)
    }

    private var profileEditor: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            profileAvatar(draftProfileImage, size: 88)

                            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                Label(draftProfileImage == nil ? "Choose Photo" : "Change Photo",
                                      systemImage: "camera.fill")
                                    .font(.system(size: 14, weight: .semibold))
                            }

                            if draftProfileImage != nil {
                                Button("Remove Photo", role: .destructive) {
                                    draftProfileImage = nil
                                    selectedPhoto = nil
                                }
                                .font(.system(size: 13, weight: .semibold))
                            }
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)

                    TextField("Display name", text: $draftDisplayName)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                }
            }
            .task(id: selectedPhoto) {
                guard let selectedPhoto,
                      let data = try? await selectedPhoto.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                draftProfileImage = image
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { editingProfile = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveProfile)
                        .disabled(draftDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
        .tint(theme.accent)
    }

    private func saveProfile() {
        do {
            try auth.updateDisplayName(draftDisplayName)
            auth.updateProfileImage(draftProfileImage)
            editingProfile = false
            toast.show("Profile saved.")
        } catch {
            toast.show(error.localizedDescription)
        }
    }

    private func profileAvatar(_ image: UIImage?, size: CGFloat) -> some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(auth.initials)
                    .font(.system(size: size * 0.34, weight: .heavy))
                    .foregroundStyle(theme.onAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.brandGradient)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(theme.border, lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 18, weight: .bold)).foregroundStyle(color)
            Text(label).font(.system(size: 11)).foregroundStyle(theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Theme

    private var themePicker: some View {
        VStack(spacing: 8) {
            SectionLabel("Theme")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(AppTheme.allCases) { option in
                    let palette = option.palette
                    let selected = option == theme.current
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) { theme.current = option }
                        Haptics.tap(theme.haptics)
                    } label: {
                        HStack(spacing: 8) {
                            HStack(spacing: -5) {
                                Circle().fill(palette.accent).frame(width: 16, height: 16)
                                Circle().fill(palette.accent2).frame(width: 16, height: 16)
                            }
                            Text(option.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.text)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(palette.bg, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(selected ? theme.accent : theme.border, lineWidth: selected ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Preferences

    private var preferences: some View {
        VStack(spacing: 8) {
            SectionLabel("Training Preferences")
            VStack(spacing: 12) {
                settingRow("Weight Unit", "Applied across sets & charts") {
                    Picker("Weight Unit", selection: $theme.unit) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                }
                Divider().overlay(theme.border)
                settingRow("Default Rest Timer", "Starts when you check off a set") {
                    Picker("Default Rest Timer", selection: $theme.restSeconds) {
                        ForEach(ThemeManager.restOptions, id: \.self) { Text("\($0) sec").tag($0) }
                    }
                    .labelsHidden()
                }
                Divider().overlay(theme.border)
                settingRow("Haptic Feedback", nil) {
                    Toggle("Haptic Feedback", isOn: $theme.haptics).labelsHidden()
                }
            }
            .card()
        }
    }

    private var integrations: some View {
        VStack(spacing: 8) {
            SectionLabel("Integrations")
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(Color.danger)
                        .frame(width: 34, height: 34)
                        .background(Color.danger.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
                    settingRow("Apple HealthKit Sync", healthSubtitle) {
                        Toggle("Apple HealthKit Sync", isOn: healthBinding).labelsHidden()
                    }
                }
                if theme.healthKit {
                    Divider().overlay(theme.border)
                    syncProgress
                    Divider().overlay(theme.border)
                    settingRow("Health Access", "Distance, heart rate and calories need access") {
                        Button("Review") { reviewHealthAccess() }
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
            }
            .card()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active, theme.healthKit else { return }
            bodyWeight = await HealthKitManager.latestBodyWeight()
        }
    }

    /// Shows the permission sheet for anything not yet asked about. iOS never re-asks about types
    /// already answered, so otherwise this opens the Health app where they can be changed.
    private func reviewHealthAccess() {
        Task {
            if await HealthKitManager.hasUnansweredAccess() {
                _ = await HealthKitManager.requestAccess()
                await HealthKitManager.sync(context)
            } else {
                toast.show("Turn on all categories in Health › Sharing › Apps › IronLog")
                if let url = URL(string: "x-apple-health://") { await UIApplication.shared.open(url) }
            }
        }
    }

    private var syncProgress: some View {
        VStack(spacing: 8) {
            ProgressView(value: healthSync.progress)
                .tint(theme.accent)
                .animation(.easeInOut(duration: 0.25), value: healthSync.progress)
                .accessibilityLabel("Apple Health sync progress")
            HStack {
                Text(healthSync.message.isEmpty ? "Not synced yet" : healthSync.message)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondary)
                Spacer()
                Button(healthSync.isSyncing ? "Syncing…" : "Sync Now") {
                    Task { await HealthKitManager.sync(context) }
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(healthSync.isSyncing)
            }
        }
    }

    private var healthSubtitle: String {
        guard theme.healthKit else { return "Sync workouts & estimated calories" }
        guard let bodyWeight else { return "Syncing workouts. Add your weight in Health to include calories." }
        return "Syncing workouts & calories (weight \(theme.unit.label(bodyWeight)))"
    }

    private var healthBinding: Binding<Bool> {
        Binding(get: { theme.healthKit }, set: { enabled in
            theme.healthKit = enabled
            guard enabled else { return }
            Task {
                guard await HealthKitManager.requestAccess() else {
                    theme.healthKit = false
                    toast.show("Allow IronLog in Health › Sharing › Apps")
                    return
                }
                bodyWeight = await HealthKitManager.latestBodyWeight()
                await HealthKitManager.sync(context)
            }
        })
    }

    private func settingRow<Control: View>(_ title: String, _ subtitle: String?,
                                           @ViewBuilder control: () -> Control) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.text)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(theme.secondary)
                }
            }
            Spacer()
            control()
        }
    }

    // MARK: Backup

    private var account: some View {
        VStack(spacing: 8) {
            SectionLabel("Account & Backup")
            ShareLink(item: CSVExport(text: Backup.csv(sessions)),
                      preview: SharePreview("IronLog History (CSV)")) {
                exportRow("Export History (CSV)", theme.accent)
            }
            ShareLink(item: JSONExport(data: Backup.json(sessions: sessions, attendance: attendance,
                                                        exercises: exercises, templates: templates)),
                      preview: SharePreview("IronLog Backup (JSON)")) {
                exportRow("Export Backup (JSON)", theme.accent2)
            }
            Button { confirmingSignOut = true } label: {
                Text("Sign Out")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.danger)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: theme.radius))
                    .overlay(RoundedRectangle(cornerRadius: theme.radius).stroke(Color.danger.opacity(0.3)))
            }
        }
    }

    private func exportRow(_ title: String, _ color: Color) -> some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
            Spacer()
            Image(systemName: "square.and.arrow.up").foregroundStyle(theme.secondary)
        }
        .card()
    }
}

// MARK: - Export

nonisolated struct CSVExport: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName("ironlog-history.csv")
    }
}

nonisolated struct JSONExport: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName("ironlog-backup.json")
    }
}

/// Exports always use kilograms, matching how weights are stored.
enum Backup {
    private struct Document: Encodable {
        struct Session: Encodable {
            let id: UUID, title: String, date: Date, durationSeconds: Int
            let totalVolumeKg: Double, totalSets: Int, exercises: [LoggedExercise]
        }
        struct Day: Encodable {
            let date: String, status: String, note: String, sessionID: UUID?
        }
        struct Movement: Encodable {
            let name: String, muscleGroup: String, equipment: String, prKg: Double, isCustom: Bool
        }
        struct Routine: Encodable {
            let title: String, muscles: String, durationMinutes: Int, tag: String
            let isCustom: Bool, exercises: [TemplateExercise]
        }
        let exportedAt: Date
        let sessions: [Session], attendance: [Day], exercises: [Movement], templates: [Routine]
    }

    static func json(sessions: [WorkoutSession], attendance: [AttendanceEntry],
                     exercises: [Exercise], templates: [WorkoutTemplate]) -> Data {
        let document = Document(
            exportedAt: .now,
            sessions: sessions.map {
                .init(id: $0.id, title: $0.title, date: $0.date, durationSeconds: $0.durationSeconds,
                      totalVolumeKg: $0.totalVolume, totalSets: $0.totalSets, exercises: $0.exercises)
            },
            attendance: attendance.map {
                .init(date: $0.dateKey, status: $0.statusRaw, note: $0.note, sessionID: $0.session?.id)
            },
            exercises: exercises.map {
                .init(name: $0.name, muscleGroup: $0.muscleGroup, equipment: $0.equipment,
                      prKg: $0.prWeight, isCustom: $0.isCustom)
            },
            templates: templates.map {
                .init(title: $0.title, muscles: $0.muscles, durationMinutes: $0.duration, tag: $0.tag,
                      isCustom: $0.isCustom, exercises: $0.exercises)
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(document)) ?? Data()
    }

    static func csv(_ sessions: [WorkoutSession]) -> String {
        var rows = [["Date", "Workout", "Duration (min)", "Exercise", "Set", "Weight (kg)", "Reps"]]
        for session in sessions {
            for exercise in session.exercises {
                for (index, set) in exercise.sets.enumerated() {
                    rows.append([
                        DateKey.string(from: session.date), session.title, "\(session.durationSeconds / 60)",
                        exercise.name, "\(index + 1)", WeightUnit.kg.format(set.weight), "\(set.reps)",
                    ])
                }
            }
        }
        return rows.map { row in
            row.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ",")
        }.joined(separator: "\n")
    }
}
