import SwiftUI
import CharlesCore

struct ReportsView: View {
    @EnvironmentObject var state: AppState
    @State private var reports: [Report] = []
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Reports").font(.headline)
                Spacer()
                Button("Evening now") { generate(.evening) }.disabled(busy)
                Button("Morning now") { generate(.morning) }.disabled(busy)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            List(reports) { r in
                VStack(alignment: .leading) {
                    Text("\(r.kind.rawValue.capitalized) — \(r.day)").bold()
                    Text(.init(r.contentMarkdown)).font(.caption)
                }
            }
        }
        .padding(8)
        .onAppear(perform: reload)
    }

    private func reload() { reports = (try? state.store.recentReports(limit: 20)) ?? [] }

    private func generate(_ kind: ReportKind) {
        busy = true; error = nil
        Task {
            let result = kind == .evening ? await state.generateEveningReport()
                                          : await state.generateMorningReport()
            switch result {
            case .success: reload()
            case .failure(let e): error = "\(e)"
            }
            busy = false
        }
    }
}
