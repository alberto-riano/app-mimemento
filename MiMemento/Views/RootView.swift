import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var celebration = FinishCelebration()
    @State private var account = AccountStore.shared
    @State private var pair = PairStore.shared
    @State private var friends = FriendsStore.shared
    @AppStorage(SetupStep.welcomeSeenKey) private var hasSeenWelcome = false
    @State private var showsWelcome = false
    /// Las solicitudes sin contestar. Va aparte porque, si cambia a la vez que desaparece «Nosotros», iOS deja puesto el número anterior.
    @State private var badge = 0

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
            Tab("Perfil", systemImage: "person.crop.circle.fill") { ProfileView() }
                .badge(badge)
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
        .fullScreenCover(isPresented: $showsWelcome) {
            SetupView(start: .account)
                .environment(account)
                .environment(pair)
                .environment(friends)
        }
        .task { await welcome() }
        .task(id: friends.requestCount) {
            try? await Task.sleep(for: .seconds(0.3))
            if !Task.isCancelled { badge = friends.requestCount }
        }
        .alert("Nosotros", isPresented: Binding { pair.message != nil } set: { if !$0 { pair.message = nil } }) {
        } message: {
            Text(pair.message ?? "")
        }
    }

    /// La bienvenida, una sola vez y solo sin cuenta. Si la app se ha abierto con una invitación, manda la invitación.
    private func welcome() async {
        guard !hasSeenWelcome, !account.isSignedIn else { return }
        try? await Task.sleep(for: .seconds(0.5))
        guard !Task.isCancelled, pair.invitation == nil else { return }
        hasSeenWelcome = true
        showsWelcome = true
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
