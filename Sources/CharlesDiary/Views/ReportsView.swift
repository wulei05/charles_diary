import SwiftUI
import CharlesCore

struct ReportsView: View {
    @EnvironmentObject var state: AppState
    @State private var selectedDate = Date()
    @State private var dayReports: [Report] = []
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Reports").font(.headline)
                Spacer()
                Menu("Generate") {
                    Button("Morning now") { run { await state.generateMorningReport() } }
                    Button("Evening now") { run { await state.generateEveningReport() } }
                    Button("Weekly now") { run { await state.generateWeeklyReport() } }
                }
                .disabled(busy)
                .fixedSize()
            }

            HStack(spacing: 8) {
                DatePicker("Date", selection: $selectedDate, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .onChange(of: selectedDate) { _ in loadDay() }
                Button("Today") { selectedDate = Date(); loadDay() }
                    .font(.caption)
                if busy { ProgressView().controlSize(.small) }
                Spacer()
            }

            if let error { Text(error).font(.caption).foregroundStyle(.red) }

            if dayReports.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.largeTitle).foregroundStyle(.secondary)
                    Text("\(Store.dayString(selectedDate)) 没有报告")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(dayReports) { r in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(title(for: r.kind)) — \(r.day)")
                                    .font(.subheadline).bold()
                                Text(.init(r.contentMarkdown))
                                    .font(.caption)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Divider()
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(8)
        .onAppear(perform: loadDay)
    }

    private func title(for kind: ReportKind) -> String {
        switch kind {
        case .morning: return "☀️ Morning"
        case .evening: return "🌙 Evening"
        case .weekly:  return "📊 Weekly"
        }
    }

    private func loadDay() {
        let day = Store.dayString(selectedDate)
        var out: [Report] = []
        if let m = try? state.store.report(kind: .morning, day: day) { out.append(m) }
        if let e = try? state.store.report(kind: .evening, day: day) { out.append(e) }
        if let w = try? state.store.report(kind: .weekly, day: day) { out.append(w) }
        dayReports = out
    }

    private func run(_ block: @escaping () async -> Result<Report, Error>) {
        busy = true; error = nil
        Task {
            switch await block() {
            case .success:
                selectedDate = Date()   // jump to today so the fresh report shows
                loadDay()
            case .failure(let e):
                error = "\(e)"
            }
            busy = false
        }
    }
}
