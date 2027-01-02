import SwiftData
import SwiftUI

/// La pestaña Perfil: tu cuenta, tu pareja, tus amigos, tus estadísticas y los ajustes, todo en un sitio.
struct ProfileView: View {
    /// Por valor: las estadísticas llevan a las fichas también por valor, y mezclado con enlaces directos se repite la pantalla.
    private enum Page: Hashable { case account, partner, friends, stats, settings }

    @Environment(AccountStore.self) private var account
    @Environment(PairStore.self) private var pair
    @Environment(FriendsStore.self) private var friends
    @Query private var entries: [Entry]
    @AppStorage(SetupStep.hiddenKey) private var hidesSetup = false
    @State private var setupStart: SetupStep?

    private var progress: SetupProgress { SetupProgress(account: account, pair: pair, friends: friends) }

    var body: some View {
        NavigationStack {
            List {
                if account.isSignedIn {
                    Section { NavigationLink(value: Page.account) { identity } }
                    if !hidesSetup, let next = progress.next() { setup(next) }
                } else {
                    signIn
                }

                Section("Compartir") {
                    NavigationLink(value: Page.partner) {
                        LabeledContent { Text(pair.state == nil ? "Sin vincular" : pair.partnerName) } label: { RowLabel("Pareja", symbol: "heart.fill", color: .pink) }
                    }
                    NavigationLink(value: Page.friends) {
                        LabeledContent { Text(friendsStatus) } label: { RowLabel("Amigos", symbol: "person.2.fill", color: .blue) }
                    }
                }

                Section("Tu biblioteca") {
                    NavigationLink(value: Page.stats) { totals }
                }

                Section {
                    NavigationLink(value: Page.settings) { RowLabel("Ajustes", symbol: "gearshape.fill", color: .gray) }
                } footer: {
                    Text("Importar de Goodreads, copia de seguridad, portadas y catálogo.")
                }
            }
            .navigationTitle("Perfil")
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .account: AccountView()
                case .partner: PartnerView()
                case .friends: FriendsView()
                case .stats: StatsView()
                case .settings: SettingsView()
                }
            }
            .task(id: account.me?.id) { if account.isSignedIn { try? await friends.refresh() } }
            .refreshable { await pair.refresh(); try? await friends.refresh() }
            .sheet(item: $setupStart) { SetupView(start: $0) }
        }
    }

    private var signIn: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.fill").font(.system(size: 48)).foregroundStyle(.tint).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Entra con tu cuenta").font(.title3.bold())
                        Text("Para compartir con tu pareja y seguir a tus amigos.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                SignInButton { setupStart = progress.next() }
            }
            .padding(.vertical, 8)
        } footer: {
            Text("Es opcional. Sin cuenta, la app funciona igual y tu biblioteca se queda en este iPhone.")
        }
    }

    private var identity: some View {
        HStack(spacing: 14) {
            Text(account.name.first.map { String($0).uppercased() } ?? "?")
                .font(.title2.bold())
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(.tint, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name.isEmpty ? "Tu cuenta" : account.name).font(.title3.bold()).lineLimit(1)
                Text(friends.profile.map { "@\($0.username)" } ?? "Nombre, sesión y privacidad").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func setup(_ next: SetupStep) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Completa tu perfil").font(.headline)
                    Spacer()
                    Text("\(progress.done.count) de \(SetupStep.allCases.count)").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
                ProgressView(value: Double(progress.done.count), total: Double(SetupStep.allCases.count)).accessibilityHidden(true)
                Label("Siguiente: \(next.title.prefix(1).lowercased() + next.title.dropFirst())", systemImage: next.symbol)
                    .labelStyle(.compact).font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button("Continuar") { setupStart = next }.buttonStyle(.borderedProminent)
                    Spacer()
                    Button("Ocultar") { withAnimation { hidesSetup = true } }.buttonStyle(.borderless).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private var totals: some View {
        let stats = LibraryStats(entries, year: nil)
        return VStack(alignment: .leading, spacing: 14) {
            LabeledContent { Text("En total") } label: { RowLabel("Estadísticas", symbol: "chart.bar.fill", color: .orange) }
            HStack {
                total(stats.count(.book), "Libros", .book)
                total(stats.count(.movie), "Películas", .movie)
                total(stats.count(.series), "Series", .series)
            }
        }
        .padding(.vertical, 6)
    }

    private func total(_ count: Int, _ title: String, _ kind: MediaKind) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(count)").font(.title2.bold()).monospacedDigit()
            Text(title).font(.caption.weight(.medium)).foregroundStyle(Theme.color(kind)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var friendsStatus: String {
        guard friends.profile != nil else { return "Sin @usuario" }
        if friends.requestCount > 0 { return friends.requestCount == 1 ? "1 solicitud" : "\(friends.requestCount) solicitudes" }
        return friends.people.map { "Sigues a \($0.following.filter { $0.following == .accepted }.count)" } ?? ""
    }
}

/// Fila con el icono en un cuadrado de color, como en los Ajustes del iPhone.
struct RowLabel: View {
    let title: String
    let symbol: String
    let color: Color
    @ScaledMetric private var size = 29

    init(_ title: String, symbol: String, color: Color) {
        (self.title, self.symbol, self.color) = (title, symbol, color)
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color, in: .rect(cornerRadius: size * 0.24))
        }
    }
}

#Preview {
    ProfileView().environment(AccountStore.shared).environment(PairStore.preview).environment(FriendsStore.shared).modelContainer(AppDatabase.preview)
}
