import SwiftUI
import CharlesCore

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var aiSaved = false

    @State private var sources: [CLISource] = []
    @State private var newLabel = ""
    @State private var newCommand = ""
    @State private var testOutput: [Int64: String] = [:]
    @State private var testing: Set<Int64> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                aiSection
                cliSection
                permissionsSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .onAppear {
            baseURL = state.aiSettings.baseURL
            apiKey = state.aiSettings.apiKey
            model = state.aiSettings.model
            reload()
        }
    }

    // MARK: - AI

    private var aiSection: some View {
        GroupBox("AI Provider (OpenAI-compatible)") {
            VStack(alignment: .leading, spacing: 8) {
                field("Base URL") { TextField("https://api.deepseek.com", text: $baseURL).textFieldStyle(.roundedBorder) }
                field("API Key") { SecureField("sk-…", text: $apiKey).textFieldStyle(.roundedBorder) }
                field("Model") { TextField("deepseek-chat", text: $model).textFieldStyle(.roundedBorder) }
                HStack {
                    Button("Save") {
                        state.saveAISettings(AISettings(baseURL: baseURL, apiKey: apiKey, model: model))
                        aiSaved = true
                    }
                    if aiSaved { Text("Saved ✓").font(.caption).foregroundStyle(.green) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - CLI data sources

    private var cliSection: some View {
        GroupBox("CLI data sources (run when generating reports)") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach($sources) { $s in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Toggle("", isOn: $s.enabled)
                                .labelsHidden()
                                .onChange(of: s.enabled) { _ in persist(s) }
                            TextField("Name", text: $s.label)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { persist(s) }
                            if let id = s.id, testing.contains(id) {
                                ProgressView().controlSize(.small)
                            } else {
                                Button("Test") { runTest(s) }
                            }
                            Button(role: .destructive) { remove(s) } label: {
                                Image(systemName: "trash")
                            }.buttonStyle(.plain)
                        }
                        TextField("shell command", text: $s.command, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption.monospaced())
                            .lineLimit(1...4)
                            .onSubmit { persist(s) }
                        if let id = s.id, let out = testOutput[id] {
                            ScrollView {
                                Text(out).font(.caption2.monospaced())
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(6)
                            }
                            .frame(maxHeight: 140)
                            .background(Color.secondary.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        Divider()
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Add source").font(.caption).foregroundStyle(.secondary)
                    TextField("Name", text: $newLabel).textFieldStyle(.roundedBorder)
                    TextField("shell command, e.g. cd ~/proj && git log --oneline --since=midnight",
                              text: $newCommand, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                        .lineLimit(1...4)
                    Button("Add") { add() }
                        .disabled(newLabel.isEmpty || newCommand.isEmpty)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Permissions

    private var permissionsSection: some View {
        GroupBox("Permissions") {
            VStack(alignment: .leading, spacing: 8) {
                Label(
                    PermissionsManager.hasAccessibility() ? "Accessibility: granted" : "Accessibility: NOT granted",
                    systemImage: PermissionsManager.hasAccessibility() ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .foregroundStyle(PermissionsManager.hasAccessibility() ? .green : .orange)
                Button("Request Accessibility") { PermissionsManager.requestAccessibility() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func field<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            content()
        }
    }

    private func reload() { sources = (try? state.store.cliSources()) ?? [] }

    private func persist(_ s: CLISource) { try? state.store.updateCLISource(s) }

    private func remove(_ s: CLISource) {
        if let id = s.id { try? state.store.deleteCLISource(id: id); testOutput[id] = nil }
        reload()
    }

    private func add() {
        var s = CLISource(label: newLabel, command: newCommand)
        try? state.store.addCLISource(&s)
        newLabel = ""; newCommand = ""
        reload()
    }

    private func runTest(_ s: CLISource) {
        guard let id = s.id else { return }
        testing.insert(id)
        Task {
            let result = await Task.detached(priority: .utility) {
                CLIRunner.run(command: s.command)
            }.value
            testOutput[id] = result.timedOut ? "(timed out)"
                : (result.output.isEmpty ? "(no output)" : result.output)
            testing.remove(id)
        }
    }
}
