import SwiftUI
import CharlesCore

struct TodayView: View {
    @EnvironmentObject var state: AppState
    @State private var intervals: [ActivityInterval] = []

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Today").font(.headline)
                Spacer()
                Button(state.isSampling ? "Pause" : "Resume") {
                    state.isSampling ? state.stopSampling() : state.startSampling()
                }
            }
            List(intervals) { i in
                VStack(alignment: .leading) {
                    Text(i.isIdle ? "Idle" : i.appName).bold()
                    if let label = i.tabTitle ?? i.tabUrl ?? i.windowTitle {
                        Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text("\(Int(i.durationSeconds/60)) min").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .onAppear(perform: reload)
    }

    private func reload() {
        intervals = (try? state.store.intervals(on: Store.dayString(Date())))?.reversed().map { $0 } ?? []
    }
}
