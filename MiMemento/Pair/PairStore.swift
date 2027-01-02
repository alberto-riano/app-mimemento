import Foundation
import Observation
import SwiftData

/// El espacio «Nosotros»: guarda la copia local, la une con la biblioteca y la sincroniza con el servidor. Solo existe con una pareja vinculada.
@MainActor
@Observable
final class PairStore {
    static let shared = PairStore(
        context: AppDatabase.shared.mainContext,
        account: .shared,
        file: URL.applicationSupportDirectory.appending(path: "Nosotros.json")
    )

    /// Si has dejado que se compartan tus libros, elegido al invitar o al aceptar.
    static let sharesBooksKey = "pair.sharesBooks"
    private static let batchSize = 100

    private(set) var state: PairState? {
        didSet {
            if state?.records != oldValue?.records { books = PairBooks(state?.readings(of: state?.role.other ?? .guest) ?? []) }
        }
    }
    /// Los libros de la otra persona.
    private(set) var books = PairBooks([])
    /// Invitación abierta con el enlace, a falta de decir que sí.
    var invitation: PairInvitation?
    /// Algo que ha pasado sin que tocaras nada, para enseñarlo en un aviso.
    var message: String?
    /// La guía está abierta y ya enseña que te has vinculado: un aviso encima la cerraría.
    var isGuiding = false
    /// Lo que impide sincronizar, si hay algo.
    private(set) var syncError: String?

    @ObservationIgnored private let context: ModelContext
    /// `nil` en las vistas previas: no hay servidor.
    @ObservationIgnored private let account: AccountStore?
    /// `nil` en las vistas previas y en los tests: no se guarda.
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var publishing: Task<Void, Never>?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var syncing: Task<Void, Never>?

    init(context: ModelContext, account: AccountStore?, file: URL?, state: PairState? = nil) {
        self.context = context
        self.account = account
        self.file = file
        let saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(PairState.self, from: $0) }
        self.state = state ?? (account?.isSignedIn == true ? saved : nil)
        books = PairBooks(self.state?.readings(of: self.state?.role.other ?? .guest) ?? [])
    }

    var partnerName: String {
        [state?.partnerName, account?.me?.pair?.partnerName].compactMap { $0 }.first { !$0.isEmpty } ?? "Tu pareja"
    }

    // MARK: Vincular y desvincular

    func accept(_ code: String, sharesBooks: Bool) async throws {
        guard let account else { return }
        UserDefaults.standard.set(sharesBooks, forKey: Self.sharesBooksKey)
        account.update(try await account.api.accept(code: code))
        follow(account.me?.pair, announce: false)
        await refresh()
    }

    /// Deshace la pareja para los dos. Las bibliotecas no cambian.
    func unlink() async throws {
        guard let account else { return }
        try await account.api.unlink()
        forget()
        _ = try? await account.refresh()
    }

    func signOut() async {
        await account?.signOut()
        forget()
    }

    func deleteAccount() async throws {
        try await account?.delete()
        forget()
    }

    /// Pone este iPhone de acuerdo con lo que dice el servidor.
    private func follow(_ pair: Me.Pair?, announce: Bool = true) {
        guard let pair else {
            if state != nil {
                forget()
                message = "Ya no estáis vinculados, así que «Nosotros» se ha cerrado. Tu biblioteca y tus notas siguen igual."
            }
            return
        }
        guard state?.pairID != pair.id else { return }
        forget()
        state = PairState(role: pair.role, pairID: pair.id)
        save()
        if announce, !isGuiding, pair.role == .owner {
            message = "\(partnerName) ha aceptado tu invitación. Tenéis una pestaña nueva: «Nosotros»."
        }
    }

    private func forget() {
        publishing?.cancel()
        sending?.cancel()
        state = nil
        syncError = nil
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: Sincronizar

    /// Al abrir la app, al tirar de la lista y cada poco con «Nosotros» delante. Sin cuenta no hace nada.
    func refresh() async {
        guard let account, account.isSignedIn else { return }
        // Si ya hay una en marcha, se espera a que acabe y se hace otra: puede haber cambios nuevos.
        let previous = syncing
        let task = Task {
            await previous?.value
            guard account.isSignedIn else { return }
            do {
                follow(try await account.refresh().pair)
                try await exchange(account.api)
                syncError = nil
            } catch APIError.signedOut {
                account.forget()
                forget()
                message = APIError.signedOut.localizedDescription
            } catch is CancellationError {
            } catch {
                syncError = error.localizedDescription
            }
        }
        syncing = task
        await task.value
    }

    private func exchange(_ api: API) async throws {
        guard let id = state?.pairID else { return }
        if state?.isLoading == true { try await load(api) }
        while let state, state.pairID == id {
            let (items, deletes) = state.outgoing(limit: Self.batchSize)
            let response = try await api.sync(SyncRequest(
                pair: id, cursor: state.cursor,
                saves: try items.map {
                    let item = String(decoding: try JSONEncoder().encode($0.item), as: UTF8.self)
                    return .init(name: $0.item.recordName, item: item, stamp: $0.item.stamp, version: $0.version)
                },
                deletes: deletes
            ))
            // Mientras llegaba se ha podido desvincular.
            guard self.state?.pairID == id else { return }
            let sent = Dictionary(uniqueKeysWithValues: items.map { ($0.item.recordName, $0.item) })
            update { state in
                for saved in response.saved { if let item = sent[saved.name] { state.didUpload(item, version: saved.version) } }
                deletes.forEach { state.didDelete($0) }
                response.missing.forEach { state.uploadedMissing($0) }
                Self.receive(response.conflicts + response.changes, deleted: response.deleted, in: &state)
                state.received(upTo: response.cursor)
            }
            applyWatched()
            publish()
            if !response.more, self.state?.hasChanges != true { return }
        }
    }

    /// La primera vez se recibe todo antes de tocar nada: hace falta para saber si ya estabas en este espacio.
    private func load(_ api: API) async throws {
        guard var new = state else { return }
        var more = true
        while more {
            let response = try await api.sync(SyncRequest(pair: new.pairID, cursor: new.cursor))
            Self.receive(response.changes, deleted: response.deleted, in: &new)
            new.received(upTo: response.cursor)
            more = response.more
        }
        guard state?.pairID == new.pairID else { return }
        // Lo que se haya añadido aquí mientras tanto.
        for stored in state?.records.values.filter(\.needsUpload) ?? [] { new.put(stored.item) }
        new.didLoad(name: account?.name ?? "", sharesBooks: UserDefaults.standard.bool(forKey: Self.sharesBooksKey))
        update { $0 = new }
        applyWatched()
        update { $0.didRecover() }
        publish()
    }

    /// Lo que no se entiende, porque lo ha escrito una versión más nueva de la app, se salta.
    private static func receive(_ records: [SyncResponse.Record], deleted: [String], in state: inout PairState) {
        for record in records {
            guard let item = try? JSONDecoder().decode(PairItem.self, from: Data(record.item.utf8)), item.recordName == record.name else { continue }
            state.receive(item, version: record.version)
        }
        deleted.forEach { state.receiveDeletion($0) }
    }

    /// Un cambio de aquí se sube enseguida, juntando los que vayan seguidos.
    private func sendSoon() {
        guard file != nil else { return }
        sending?.cancel()
        sending = Task {
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { await refresh() }
        }
    }

    // MARK: Lista conjunta

    func rename(_ name: String) {
        update { $0.put(.member($0.role, name: name, sharesBooks: $0.sharesBooks)) }
    }

    func setSharesBooks(_ shares: Bool) {
        update { $0.put(.member($0.role, name: $0.name(of: $0.role) ?? "", sharesBooks: shares)) }
        publish()
    }

    /// Lo añade a pendientes. Si ya estaba en la lista, lo deja como está.
    func add(_ entry: Entry) {
        guard let state, title(for: entry) == nil else { return }
        update { $0.put(.title(SharedTitle(entry, addedBy: state.role))) }
    }

    func remove(_ title: SharedTitle) {
        update { $0.remove(PairItem.titleName(title.id)) }
        publish()
    }

    func title(for entry: Entry) -> SharedTitle? {
        guard entry.kind != .book else { return nil }
        return state?.titles.first { PairLibrary.isSame(entry, $0) }
    }

    func entry(for title: SharedTitle) -> Entry? { PairLibrary(entries).entry(for: title) }

    /// «La vimos juntos»: lo apunta en tu biblioteca y, cuando le llegue, en la de la otra persona.
    @discardableResult
    func markWatched(_ title: SharedTitle, on date: Date, rating: Int?) -> Entry? {
        guard state?.title(id: title.id) != nil else { return nil }
        update { $0.setWatched(title.id, on: date) }
        applyWatched()
        let entry = entry(for: title)
        if let rating { entry?.rate(rating, on: date) }
        try? context.save()
        publish()
        return entry
    }

    /// Desde la ficha de algo de tu biblioteca, esté o no en la lista.
    func markWatched(_ entry: Entry, on date: Date) {
        add(entry)
        guard let title = title(for: entry) else { return }
        markWatched(title, on: date, rating: nil)
    }

    /// Deshace «La vimos juntos». Lo apuntado en las bibliotecas se queda.
    func markPending(_ title: SharedTitle) {
        update { $0.setWatched(title.id, on: nil) }
        publish()
    }

    // MARK: Unión con la biblioteca

    private var entries: [Entry] { (try? context.fetch(FetchDescriptor<Entry>())) ?? [] }

    /// La biblioteca ha cambiado. Espera un poco para no hacerlo con cada letra.
    func libraryChanged() {
        guard state != nil else { return }
        publishing?.cancel()
        publishing = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { publish() }
        }
    }

    func publish() {
        guard state != nil else { return }
        let library = PairLibrary(entries)
        update { $0.publish(library) }
    }

    /// Apunta en la biblioteca lo que la otra persona ha marcado como visto juntos. Lo que ya tenías visto no se toca.
    private func applyWatched() {
        guard let state, !state.isLoading else { return }
        let new = state.unappliedWatched
        guard !new.isEmpty else { return }
        if !state.isRecovering {
            let library = PairLibrary(entries)
            for title in new {
                let entry = library.entry(for: title) ?? {
                    let entry = title.makeEntry()
                    context.insert(entry)
                    return entry
                }()
                if entry.status != .finished { entry.setStatus(.finished, on: title.watchedAt ?? .now) }
            }
            do { try context.save() } catch { return }
        }
        update { state in new.forEach { state.markApplied($0.id) } }
    }

    private func update(_ change: (inout PairState) -> Void) {
        guard var new = state else { return }
        change(&new)
        guard new != state else { return }
        let hadChanges = state?.records != new.records || state?.pendingDeletes != new.pendingDeletes
        state = new
        save()
        if hadChanges, new.hasChanges { sendSoon() }
    }

    private func save() {
        guard let file, let state, let data = try? JSONEncoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

extension PairStore {
    /// Un espacio con unos ejemplos, para las vistas previas de Xcode.
    static let preview: PairStore = {
        var state = PairState(role: .owner, pairID: "preview")
        state.put(.member(.owner, name: "Alberto", sharesBooks: true))
        state.put(.member(.guest, name: "Ana", sharesBooks: true))
        state.put(.title(SharedTitle(Entry(kind: .movie, title: "Vidas pasadas", year: 2023, creator: "Celine Song"), addedBy: .guest)))
        state.put(.title(SharedTitle(Entry(kind: .series, title: "The Bear", year: 2022), addedBy: .owner)))
        let book = Entry(kind: .book, title: "Nada", status: .inProgress, creator: "Carmen Laforet", length: 304)
        book.progress = 120
        if let reading = SharedReading(book) { state.put(.reading(.guest, reading)) }
        return PairStore(context: AppDatabase.preview.mainContext, account: nil, file: nil, state: state)
    }()
}
