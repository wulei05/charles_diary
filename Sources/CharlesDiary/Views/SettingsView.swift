import SwiftUI
import CharlesCore

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var model = ""

    var body: some View {
        Form {
            Section("AI Provider (OpenAI-compatible)") {
                TextField("Base URL", text: $baseURL)
                SecureField("API Key", text: $apiKey)
                TextField("Model", text: $model)
                Button("Save") {
                    state.saveAISettings(AISettings(baseURL: baseURL, apiKey: apiKey, model: model))
                }
            }
            Section("Permissions") {
                Text(PermissionsManager.hasAccessibility() ? "Accessibility: granted" : "Accessibility: NOT granted")
                Button("Request Accessibility") { PermissionsManager.requestAccessibility() }
            }
        }
        .padding(8)
        .onAppear {
            baseURL = state.aiSettings.baseURL
            apiKey = state.aiSettings.apiKey
            model = state.aiSettings.model
        }
    }
}
