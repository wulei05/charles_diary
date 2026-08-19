import SwiftUI
import CharlesCore

struct TodosView: View {
    @EnvironmentObject var state: AppState
    @State private var todos: [Todo] = []
    @State private var newTitle = ""

    var body: some View {
        VStack(alignment: .leading) {
            Text("Todos").font(.headline)
            HStack {
                TextField("New todo", text: $newTitle)
                Button("Add") { add() }.disabled(newTitle.isEmpty)
            }
            List {
                ForEach(todos) { t in
                    HStack {
                        Button {
                            try? state.store.setTodoDone(id: t.id!, done: !t.done, at: Date()); reload()
                        } label: {
                            Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                        }.buttonStyle(.plain)
                        Text(t.title).strikethrough(t.done)
                        Spacer()
                        Button(role: .destructive) {
                            try? state.store.deleteTodo(id: t.id!); reload()
                        } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(8)
        .onAppear(perform: reload)
    }

    private func reload() { todos = (try? state.store.allTodos()) ?? [] }
    private func add() {
        var t = Todo(title: newTitle)
        try? state.store.addTodo(&t); newTitle = ""; reload()
    }
}
