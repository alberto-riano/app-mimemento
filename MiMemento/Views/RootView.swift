import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView {
            Tab("Biblioteca", systemImage: "books.vertical.fill") { LibraryView() }
            Tab("Estadísticas", systemImage: "chart.bar.fill") { StatsView() }
            Tab("Ajustes", systemImage: "gearshape.fill") { SettingsView() }
        }
        .task { CoverFinder.shared.reviewOldCovers(in: context) }
    }
}

#Preview {
    RootView().modelContainer(AppDatabase.preview)
}
