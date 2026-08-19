import SwiftUI

@main
struct CharlesDiaryApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra("Charles Diary", systemImage: "calendar.day.timeline.left") {
            ContentView()
                .environmentObject(state)
                .frame(width: 420, height: 520)
                .onAppear {
                    if !state.isSampling {
                        PermissionsManager.requestAccessibility()
                        Task { await PermissionsManager.requestNotifications() }
                        state.startSampling()
                        state.startScheduler()
                    }
                }
        }
        .menuBarExtraStyle(.window)
    }
}

struct ContentView: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        TabView {
            TodayView().tabItem { Label("Today", systemImage: "clock") }
            ReportsView().tabItem { Label("Reports", systemImage: "doc.text") }
            TodosView().tabItem { Label("Todos", systemImage: "checklist") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .padding(8)
    }
}
