import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var celebration = FinishCelebration()
    @State private var pair: PairStore

    init(pair: PairStore? = nil) { _pair = State(initialValue: pair ?? .shared) }

    var body: some View {
        TabView {
            ForEach(LibrarySection.allCases) { section in
                Tab(section.title, systemImage: section.symbol) { LibraryView(section: section) }
            }
            Tab("Nosotros", systemImage: "heart.fill") { NosotrosView() }
            Tab("Recomendadas", systemImage: "person.2.fill") { RecommendationsView() }
            Tab("Estadísticas", systemImage: "chart.bar.fill") { StatsView() }
        }
        .environment(celebration)
        .environment(pair)
        .overlay {
            if let party = celebration.party {
                CelebrationView(party: party) { withAnimation(.easeOut(duration: 0.3)) { celebration.end() } }
                    .id(party.id)
            }
        }
        .task { CoverFinder.shared.reviewOldCovers(in: context) }
        .task { pair.start() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in pair.libraryChanged() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await pair.refresh() }
            case .background: pair.publish()
            default: break
            }
        }
        .sheet(item: $pair.invitation) { JoinPairView(invitation: $0).environment(pair) }
        .alert("Nosotros", isPresented: Binding { pair.message != nil } set: { if !$0 { pair.message = nil } }) {
        } message: {
            Text(pair.message ?? "")
        }
    }
}

#Preview {
    RootView().modelContainer(AppDatabase.preview)
}
