import Foundation
import Observation
import SwiftData

/// Tus amigos: el @usuario, a quién sigues y lo que les enseñas. Sin @usuario no habla con el servidor.
@MainActor
@Observable
final class FriendsStore {
    static let shared = FriendsStore(
        context: AppDatabase.shared.mainContext,
        account: .shared,
        file: URL.applicationSupportDirectory.appending(path: "Amigos.json")
    )

    private static let batchSize = 100

    /// Lo último que se ha subido, para mandar solo lo que cambia.
    private struct Uploaded: Codable {
        var userID: String
        var shelf: String
        var items: [String: ShelfItem]
    }

    /// De quién es la lista, por si se cambia de cuenta.
    private var loaded: (userID: String, people: People)?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let account: AccountStore
    /// `nil` en los tests: no se guarda.
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var uploaded: Uploaded?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var syncing: Task<Void, Never>?

    init(context: ModelContext, account: AccountStore, file: URL?) {
        self.context = context
        self.account = account
        self.file = file
        uploaded = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Uploaded.self, from: $0) }
    }

    var profile: Me.Profile? { account.me?.profile }
    var requestCount: Int { profile?.requests ?? 0 }
    /// `nil` hasta que llega por primera vez.
    var people: People? { loaded?.userID == account.me?.id ? loaded?.people : nil }

    // MARK: Perfil

    func saveProfile(_ request: ProfileRequest) async throws {
        account.update(try await account.api.saveProfile(request))
        await sync()
    }

    func deleteProfile() async throws {
        account.update(try await account.api.deleteProfile())
        loaded = nil
        forgetUploaded()
    }

    // MARK: Gente

    func refresh() async throws {
        let me = try await account.refresh()
        guard me.profile != nil else { return }
        loaded = (me.id, try await account.api.people())
        await sync()
    }

    func search(_ query: String) async throws -> [Person] { try await account.api.search(query) }

    /// Cualquier cambio con alguien. Después se pone todo al día: un seguidor nuevo estrena lo que le enseñas.
    func change(_ action: (API) async throws -> Void) async throws {
        try await action(account.api)
        try await refresh()
    }

    /// Lo que enseña alguien. Lo que no se entiende, porque lo ha escrito una versión más nueva de la app, se salta.
    func shelf(of person: Person) async throws -> FriendShelf {
        var shelf = FriendShelf(), after: String?
        repeat {
            let page = try await account.api.shelf(of: person.id, after: after)
            (shelf.sharesBooks, shelf.sharesScreen) = (page.sharesBooks, page.sharesScreen)
            shelf.items += page.items.compactMap { try? JSONDecoder().decode(ShelfItem.self, from: Data($0.utf8)) }
            after = page.next
        } while after != nil
        return shelf
    }

    // MARK: Lo que enseñas

    /// La biblioteca ha cambiado. Espera un poco para no subirlo con cada letra.
    func libraryChanged() {
        guard let profile, profile.followers > 0 else { return }
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { await sync() }
        }
    }

    /// Sube lo que haya cambiado. Si falla, se vuelve a intentar al abrir la app o con el siguiente cambio.
    func sync() async {
        let previous = syncing
        let task = Task {
            await previous?.value
            do {
                try await upload()
            } catch APIError.staleShelf {
                // Otro iPhone lo ha cambiado, o ya no hay quien lo vea.
                guard (try? await account.refresh()) != nil else { return }
                try? await upload()
            } catch {}
        }
        syncing = task
        await task.value
    }

    private func upload() async throws {
        guard let me = account.me, let profile = me.profile, profile.followers > 0 else { return forgetUploaded() }
        // Lo que hay en el servidor no lo ha subido este iPhone: se manda todo de nuevo.
        var reset = uploaded?.userID != me.id || uploaded?.shelf != profile.shelf
        var sent = reset ? [:] : uploaded?.items ?? [:]
        let wanted = ShelfItem.all(try context.fetch(FetchDescriptor<Entry>()), sharing: profile)
        var saves = wanted.values.filter { sent[$0.id] != $0 }
        var deletes = sent.keys.filter { wanted[$0] == nil }
        if profile.shelf == nil, saves.isEmpty { return }

        while reset || !saves.isEmpty || !deletes.isEmpty {
            let batch = Array(saves.prefix(Self.batchSize)), removed = Array(deletes.prefix(Self.batchSize))
            let shelf = try await account.api.saveShelf(ShelfRequest(
                base: account.me?.profile?.shelf, reset: reset,
                saves: try batch.map {
                    .init(id: $0.id, section: $0.section.rawValue, item: String(decoding: try JSONEncoder().encode($0), as: UTF8.self))
                },
                deletes: removed
            ))
            // Mientras llegaba se ha podido salir de la cuenta.
            guard var current = account.me, current.id == me.id, current.profile != nil else { return }
            batch.forEach { sent[$0.id] = $0 }
            removed.forEach { sent[$0] = nil }
            uploaded = Uploaded(userID: me.id, shelf: shelf, items: sent)
            save()
            current.profile?.shelf = shelf
            account.update(current)
            reset = false
            saves.removeFirst(batch.count)
            deletes.removeFirst(removed.count)
        }
    }

    private func forgetUploaded() {
        uploaded = nil
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(uploaded) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
