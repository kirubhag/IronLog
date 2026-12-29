//
//  IronLogApp.swift
//  IronLog
//
//  Created by Kirubhakaran Ganesan on 28/12/26.
//

import SwiftData
import SwiftUI

@main
struct IronLogApp: App {
    @StateObject private var theme = ThemeManager()
    @StateObject private var auth = AuthManager()
    @StateObject private var workout = WorkoutStore()
    @StateObject private var toast = ToastCenter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(theme)
                .environmentObject(auth)
                .environmentObject(workout)
                .environmentObject(toast)
                .preferredColorScheme(theme.colorScheme)
                .tint(theme.accent)
        }
        .modelContainer(for: [Exercise.self, WorkoutTemplate.self, WorkoutSession.self, AttendanceEntry.self]) { result in
            switch result {
            case .success(let container):
                do {
                    try SeedData.seedIfNeeded(container.mainContext)
                } catch {
                    fatalError("Could not initialize IronLog data: \(error)")
                }
            case .failure(let error): fatalError("Could not open the IronLog database: \(error)")
            }
        }
    }
}
