import SwiftData
import SwiftUI

/// Alguien con @usuario. Si te ha aceptado, lo que ha terminado y su nota, al lado de la tuya.
struct PersonView: View {
    let person: Person
    @Environment(FriendsStore.self) private var friends
    @Environment(\.dismiss) private var dismiss
    @Query private var entries: [Entry]
    @State private var section = LibrarySection.books
    @State private var shelf: FriendShelf?
    @State private var loadError: String?
    @State private var error: String?
    @State private var isWorking = false
    @State private var confirmsUnfollow = false
    @State private var confirmsBlock = false

    /// Como está ahora: la lista se pone al día con cada cambio.
    private var current: Person {
        guard let people = friends.people else { return person }
        var new = person
        new.following = people.following.first { $0.id == person.id }?.following
        new.follower = (people.followers + people.requests).first { $0.id == person.id }?.follower
        return new
    }

    var body: some View {
        let current = current
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    PersonLabel(person: person)
                    followControl(current)
                }
                .padding(.vertical, 4)
                if current.follower == .requested {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Quiere seguirte")
                        HStack {
                            Button("Aceptar") { run { try await $0.acceptFollower(person.id) } }.buttonStyle(.borderedProminent)
                            Button("Rechazar") { run { try await $0.removeFollower(person.id) } }.buttonStyle(.bordered)
                        }
                        .controlSize(.small)
                    }
                }
            } footer: {
                if current.follower == .accepted { Text("Te sigue.") }
            }

            if current.following == .accepted { library } else { locked(current) }
        }
        .navigationTitle(person.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isWorking)
        .errorAlert($error)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Más", systemImage: "ellipsis") {
                    if current.follower == .accepted {
                        Button("Que deje de seguirme", systemImage: "person.badge.minus") { run { try await $0.removeFollower(person.id) } }
                    }
                    Button("Bloquear", systemImage: "hand.raised", role: .destructive) { confirmsBlock = true }
                }
            }
        }
        .confirmationDialog("¿Bloquear a \(person.displayName)?", isPresented: $confirmsBlock, titleVisibility: .visible) {
            Button("Bloquear", role: .destructive) {
                run {
                    try await $0.block(person.id)
                    dismiss()
                }
            }
        } message: {
            Text("Dejáis de seguiros y no podréis encontraros. No se le avisa. Se deshace en Mi perfil.")
        }
        .task(id: current.following) { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder
    private func followControl(_ current: Person) -> some View {
        switch current.following {
        case nil:
            Button("Seguir", systemImage: "person.badge.plus") { run { try await $0.follow(person.id) } }.buttonStyle(.borderedProminent)
        case .requested:
            Button("Retirar la solicitud") { run { try await $0.unfollow(person.id) } }.buttonStyle(.bordered)
        case .accepted:
            Button("Dejar de seguir") { confirmsUnfollow = true }
                .buttonStyle(.bordered)
                .confirmationDialog("¿Dejar de seguir a \(person.displayName)?", isPresented: $confirmsUnfollow, titleVisibility: .visible) {
                    Button("Dejar de seguir", role: .destructive) { run { try await $0.unfollow(person.id) } }
                } message: {
                    Text("Para volver a ver sus notas tendrá que aceptarte otra vez.")
                }
        }
    }

    private func locked(_ current: Person) -> some View {
        ContentUnavailableView(
            current.following == .requested ? "Solicitud enviada" : "Sus notas son privadas",
            systemImage: "lock",
            description: Text(current.following == .requested ? "Cuando te acepte verás aquí lo que ha leído y visto." : "Pídele seguirle para ver lo que ha leído y visto.")
        )
    }

    @ViewBuilder
    private var library: some View {
        if let shelf {
            let items = shelf.items(in: section)
            let matcher = FriendMatcher(entries)
            Section {
                Picker("Sección", selection: $section) {
                    ForEach(LibrarySection.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                if items.isEmpty {
                    Text(shelf.shares(section) ? "Aquí todavía no hay nada." : "No comparte esta parte de su biblioteca.").foregroundStyle(.secondary)
                }
                ForEach(items) { item in FriendItemRow(item: item, mine: matcher.entry(for: item), friend: person.displayName) }
            } footer: {
                if let summary = summary(items) { Text(summary) }
            }
        } else if let loadError {
            Label(loadError, systemImage: "wifi.exclamationmark").foregroundStyle(.secondary)
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    private func summary(_ items: [ShelfItem]) -> String? {
        guard !items.isEmpty else { return nil }
        let ratings = items.compactMap(\.rating)
        let count = items.count == 1 ? "1 título" : "\(Format.count(items.count)) títulos"
        return ratings.isEmpty ? count : "\(count), nota media \(Format.score(Double(ratings.reduce(0, +)) / Double(ratings.count)))"
    }

    private func load() async {
        guard current.following == .accepted else { return shelf = nil }
        do {
            let new = try await friends.shelf(of: person)
            // La primera vez se abre por donde haya algo.
            if shelf == nil, new.items(in: section).isEmpty, !new.items.isEmpty { section = .screen }
            shelf = new
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func run(_ action: @escaping (API) async throws -> Void) {
        isWorking = true
        Task {
            do { try await friends.change(action) } catch { self.error = error.localizedDescription }
            isWorking = false
        }
    }
}

private struct FriendItemRow: View {
    let item: ShelfItem
    /// Lo mismo en tu biblioteca, si también lo has terminado.
    let mine: Entry?
    let friend: String

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: item.trustedCoverURL, kind: item.kind)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.headline).lineLimit(2)
                if !item.subtitle.isEmpty { Text(item.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                KindLabel(kind: item.kind)
            }
            Spacer(minLength: 0)
            if let mine {
                ScorePair(mine: mine.rating, theirs: item.rating, partner: friend)
            } else if let rating = item.rating {
                ScoreBadge(score: rating)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
