import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @State private var celebration = FinishCelebration()

    var body: some View {
        TabView {
            ForEach(LibrarySection.allCases) { section in
                Tab(section.title, systemImage: section.symbol) { LibraryView(section: section) }
            }
            Tab("Recomendadas", systemImage: "person.2.fill") { RecommendationsView() }
            Tab("Estadísticas", systemImage: "chart.bar.fill") { StatsView() }
            Tab("Ajustes", systemImage: "gearshape.fill") { SettingsView() }
        }
        .environment(celebration)
        .overlay {
            if let party = celebration.party {
                CelebrationView(party: party) { withAnimation(.easeOut(duration: 0.3)) { celebration.end() } }
                    .id(party.id)
            }
        }
        .task { CoverFinder.shared.reviewOldCovers(in: context) }
    }
}

#Preview {
    RootView().modelContainer(AppDatabase.preview)
}
