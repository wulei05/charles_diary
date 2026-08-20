import SwiftUI

@main
struct CharlesDiaryApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        Window("Charles Diary", id: "main") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 460, minHeight: 560)
                .onAppear {
                    if !state.isSampling {
                        PermissionsManager.requestAccessibility()
                        Task { await PermissionsManager.requestNotifications() }
                        state.startSampling()
                        state.startScheduler()
                    }
                }
        }
        .defaultSize(width: 480, height: 600)
    }
}

struct ContentView: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        VStack(spacing: 0) {
            TabView {
                TodayView().tabItem { Label("Today", systemImage: "clock") }
                ReportsView().tabItem { Label("Reports", systemImage: "doc.text") }
                TodosView().tabItem { Label("Todos", systemImage: "checklist") }
                SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
            }
            Divider()
            HStack {
                Circle()
                    .fill(state.isSampling ? Color.green : Color.secondary)
                    .frame(width: 8, height: 8)
                Text(state.isSampling ? "Recording" : "Paused")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .padding(8)
    }
}
