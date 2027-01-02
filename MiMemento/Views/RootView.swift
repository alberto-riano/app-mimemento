import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var celebration = FinishCelebration()
    @State private var account = AccountStore.shared
    @State private var pair = PairStore.shared
    @State private var friends = FriendsStore.shared

    var body: some View {
        TabView {
            ForEach(LibrarySection.allCases) { section in
                Tab(section.title, systemImage: section.symbol) { LibraryView(section: section) }
            }
            // Solo con una pareja vinculada, que es opcional.
            if pair.state != nil {
                Tab("Nosotros", systemImage: "heart.fill") { NosotrosView() }
            }
            Tab("Recomendadas", systemImage: "person.2.fill") { RecommendationsView() }
                .badge(friends.requestCount)
            Tab("Estadísticas", systemImage: "chart.bar.fill") { StatsView() }
        }
        .environment(celebration)
        .environment(account)
        .environment(pair)
        .environment(friends)
        .overlay {
            if let party = celebration.party {
                CelebrationView(party: party) { withAnimation(.easeOut(duration: 0.3)) { celebration.end() } }
                    .id(party.id)
            }
        }
        .task { CoverFinder.shared.reviewOldCovers(in: context) }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            pair.libraryChanged()
            friends.libraryChanged()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                pair.publish()
                Task {
                    await pair.refresh()
                    await friends.sync()
                }
            case .background: pair.publish()
            default: break
            }
        }
        .onOpenURL(perform: open)
        .sheet(item: $pair.invitation) { invitation in
            NavigationStack {
                JoinPairView(invitation: invitation)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { pair.invitation = nil } } }
            }
            .environment(account)
            .environment(pair)
        }
        .alert("Nosotros", isPresented: Binding { pair.message != nil } set: { if !$0 { pair.message = nil } }) {
        } message: {
            Text(pair.message ?? "")
        }
    }

    /// Una invitación. Si hay otra hoja abierta, se cierra antes: iOS no enseña dos a la vez.
    private func open(_ url: URL) {
        guard let invitation = PairInvitation(url.absoluteString) else { return }
        let root = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
        if let root, root.presentedViewController != nil {
            root.dismiss(animated: true) { pair.invitation = invitation }
        } else {
            pair.invitation = invitation
        }
    }
}

#Preview {
    RootView().modelContainer(AppDatabase.preview)
}
