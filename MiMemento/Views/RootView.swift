import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView {
            ForEach(LibrarySection.allCases) { section in
                Tab(section.title, systemImage: section.symbol) { LibraryView(section: section) }
            }
            Tab("Recomendadas", systemImage: "person.2.fill") { RecommendationsView() }
            Tab("Estadísticas", systemImage: "chart.bar.fill") { StatsView() }
            Tab("Ajustes", systemImage: "gearshape.fill") { SettingsView() }
        }
        .task { CoverFinder.shared.reviewOldCovers(in: context) }
    }
}

#Preview {
    RootView().modelContainer(AppDatabase.preview)
}
