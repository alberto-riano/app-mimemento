import SwiftData
import SwiftUI

struct EntryDetailView: View {
    @Bindable var entry: Entry
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(FinishCelebration.self) private var celebration: FinishCelebration?
    @State private var confirmsDelete = false

    var body: some View {
        Form {
            EntryForm(entry: entry, showsTimeline: true)
            PairSection(entry: entry)
            Section {
                Button("Eliminar de la biblioteca", role: .destructive) { confirmsDelete = true }
            }
        }
        .navigationTitle(entry.title)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("¿Eliminar «\(entry.title)»?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                dismiss()
                context.delete(entry)
                try? context.save()
            }
        } message: {
            Text("Se borrarán también tu nota y tu reseña.")
        }
        .onChange(of: entry.status) { _, status in
            if status == .finished { celebration?.celebrate(entry) }
        }
        .onDisappear { try? context.save() }
    }
}

#Preview {
    NavigationStack { EntryDetailView(entry: Entry.samples[0]) }
        .modelContainer(AppDatabase.preview)
}
