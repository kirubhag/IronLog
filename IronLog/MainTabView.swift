import SwiftData
import SwiftUI

enum AppTab {
    case home, workout, exercises, progress, profile
}

/// Shows the login gate until the user signs in or continues as a guest.
struct RootView: View {
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        ZStack(alignment: .bottom) {
            theme.bg.ignoresSafeArea()
            if auth.isSignedIn {
                MainTabView()
            } else {
                LoginView()
            }
            ToastOverlay()
        }
        .animation(.easeInOut(duration: 0.25), value: auth.isSignedIn)
    }
}

struct MainTabView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var workout: WorkoutStore
    @EnvironmentObject private var toast: ToastCenter
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var tracker = PhoneTracker()
    @AppStorage("phoneTracking") private var phoneTracking = true
    @State private var tab = AppTab.home

    var body: some View {
        TabView(selection: $tab) {
            HomeView(tab: $tab)
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)
            Group {
                if workout.active == nil {
                    TemplatesView(tab: $tab)
                } else if workout.active?.workoutKind.isStrength == false {
                    ActivityTimerView(tab: $tab)
                } else {
                    ActiveWorkoutView(tab: $tab)
                }
            }
            .tabItem { Label("Workout", systemImage: "dumbbell.fill") }
            .tag(AppTab.workout)
            ExerciseLibraryView()
                .tabItem { Label("Exercises", systemImage: "list.bullet") }
                .tag(AppTab.exercises)
            ProgressScreen()
                .tabItem { Label("Progress", systemImage: "chart.bar.fill") }
                .tag(AppTab.progress)
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.fill") }
                .tag(AppTab.profile)
        }
        .environmentObject(tracker)
        // Lives here so distance keeps counting when you switch tabs.
        .task(id: "\(workout.active?.startedAt.timeIntervalSince1970 ?? 0)-\(phoneTracking)") {
            if let active = workout.active, phoneTracking, !active.workoutKind.isStrength {
                tracker.start(kind: active.workoutKind, since: active.startedAt, base: active.distanceMeters ?? 0)
            } else {
                tracker.stop()
            }
        }
        .onChange(of: tracker.meters) { _, meters in
            guard tracker.isRunning, meters > 0 else { return }
            workout.setDistance(meters: meters, source: .iPhone)
        }
        .sheet(item: $workout.summary) { WorkoutSummarySheet(session: $0) }
        // Picks up new Health workouts and retries ones that couldn't be saved earlier.
        .task(id: scenePhase) {
            guard scenePhase == .active, theme.healthKit else { return }
            await HealthKitManager.sync(context)
        }
        // Lives here so rest completion fires on every tab.
        .task(id: workout.restEndsAt) {
            guard let end = workout.restEndsAt else { return }
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            workout.skipRest()
            Haptics.success(theme.haptics)
            toast.show("Rest complete — next set!")
        }
    }
}
