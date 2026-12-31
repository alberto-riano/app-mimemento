import CloudKit
import Foundation
import Observation
import SwiftData

/// El espacio «Nosotros» de la app: guarda la copia local, la une con la biblioteca y la manda a iCloud.
@MainActor
@Observable
final class PairStore {
    static let shared = PairStore(
        context: AppDatabase.shared.mainContext,
        file: URL.applicationSupportDirectory.appending(path: "Nosotros.json")
    )

    struct Invitation: Identifiable {
        let id = UUID()
        let metadata: CKShare.Metadata
    }

    private(set) var state: PairState? {
        didSet {
            if state?.records != oldValue?.records { books = PairBooks(state?.readings(of: state?.role.other ?? .guest) ?? []) }
        }
    }
    /// Los libros de la otra persona.
    private(set) var books = PairBooks([])
    private(set) var isWorking = false
    /// Invitación abierta, a falta de decir que sí.
    var invitation: Invitation?
    /// Para enseñar en un aviso.
    var message: String?
    /// Lo que impide subir los cambios, si hay algo.
    var syncError: String?

    @ObservationIgnored private let context: ModelContext
    /// `nil` en las vistas previas y en los tests: ni se guarda ni toca iCloud.
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var cloud: PairCloud?
    @ObservationIgnored private var publishing: Task<Void, Never>?

    init(context: ModelContext, file: URL?, state: PairState? = nil) {
        self.context = context
        self.file = file
        self.state = state
        books = PairBooks(state?.readings(of: state?.role.other ?? .guest) ?? [])
    }

    var partnerName: String { state?.partnerName ?? "Tu pareja" }
    var hasPartner: Bool { state?.partnerName != nil }

    /// Al arrancar. Sin espacio creado no se toca iCloud.
    func start() {
        guard cloud == nil, state == nil, let file, let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(PairState.self, from: data) else { return }
        connect(saved)
    }

    private func connect(_ new: PairState) {
        state = new
        syncError = nil
        if file != nil { cloud = PairCloud(store: self, state: new) }
        publish()
        save()
    }

    // MARK: Crear, unirse y salir

    func create(name: String, sharesBooks: Bool) async {
        await work {
            try await PairCloud.checkAccount()
            if let existing = try await PairCloud.findExisting() { return self.connect(existing) }
            var new = try await PairCloud.createSpace()
            new.put(.member(new.role, name: name, sharesBooks: sharesBooks))
            self.connect(new)
        }
    }

    /// Al entrar en «Nosotros» sin espacio, por si esta cuenta ya tenía uno.
    func recover() async {
        guard file != nil, state == nil, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        guard (try? await PairCloud.checkAccount()) != nil, let existing = try? await PairCloud.findExisting(), state == nil else { return }
        connect(existing)
    }

    func isCurrent(_ cloud: PairCloud) -> Bool { self.cloud === cloud }

    func inviteURL() async -> URL? {
        guard let state, file != nil else { return nil }
        return await work { try await PairCloud.inviteURL(state) }
    }

    func open(link: String) async {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.scheme == "https", url.host()?.hasSuffix("icloud.com") == true else {
            message = PairError.notALink.localizedDescription
            return
        }
        await work {
            try await PairCloud.checkAccount()
            self.receive(try await PairCloud.invitation(for: url))
        }
    }

    /// Alguien ha tocado una invitación.
    func receive(_ metadata: CKShare.Metadata) {
        guard metadata.containerIdentifier == PairCloud.containerID else { return }
        if metadata.participantRole == .owner {
            message = PairError.ownInvitation.localizedDescription
        } else {
            invitation = Invitation(metadata: metadata)
        }
    }

    /// Ya estás con alguien: antes de aceptar otra invitación hay que salir.
    var mustLeaveFirst: Bool { hasPartner }

    func accept(_ invitation: Invitation, name: String, sharesBooks: Bool) async -> Bool {
        await work {
            try await PairCloud.checkAccount()
            var new = try await PairCloud.accept(invitation.metadata)
            new.put(.member(new.role, name: name, sharesBooks: sharesBooks))
            // Los dos habéis creado un espacio: el tuyo, al que no se ha unido nadie, sobra. Sus pendientes pasan al común.
            if let mine = self.state {
                for var title in mine.pendingTitles {
                    title.addedBy = new.role
                    new.put(.title(title))
                }
                await self.cloud?.stop()
                self.forget()
                try? await PairCloud.leave(mine)
            }
            self.connect(new)
            return true
        } ?? false
    }

    func leave() async {
        guard let state else { return }
        await work {
            await self.cloud?.stop()
            do {
                if self.file != nil { try await PairCloud.leave(state) }
            } catch {
                self.cloud?.enqueue(state)
                throw error
            }
            self.forget()
        }
    }

    /// Se ha acabado desde fuera: la otra persona lo ha cerrado o ha cambiado la cuenta.
    func close(because reason: String) {
        guard state != nil else { return }
        forget()
        message = reason
    }

    private func forget() {
        publishing?.cancel()
        cloud = nil
        state = nil
        syncError = nil
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    @discardableResult
    private func work<T>(_ action: () async throws -> T) async -> T? {
        guard !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            return try await action()
        } catch {
            message = PairError.describe(error)
            return nil
        }
    }

    func refresh() async {
        guard let cloud, let state else { return }
        cloud.enqueue(state)
        do {
            try await cloud.syncNow()
            syncError = nil
        } catch {
            syncError = PairError.describe(error)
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
        guard let state else { return }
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

    // MARK: Lo que llega de iCloud

    func update(_ change: (inout PairState) -> Void) {
        guard var new = state else { return }
        change(&new)
        guard new != state else { return }
        state = new
        save()
        cloud?.enqueue(new)
    }

    func receive(_ items: [(PairItem, Data)], deleted: [String]) {
        update { state in
            for (item, fields) in items { state.receive(item, systemFields: fields) }
            deleted.forEach { state.receiveDeletion($0) }
        }
        applyWatched()
        publish()
    }

    func didFetch() {
        update { $0.didFetch() }
        publish()
    }

    func saveEngineState(_ data: Data?) {
        guard state != nil else { return }
        state?.engineState = data
        save()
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
        var state = PairState(role: .owner, zoneOwner: "preview")
        state.put(.member(.owner, name: "Alberto", sharesBooks: true))
        state.put(.member(.guest, name: "Ana", sharesBooks: true))
        state.put(.title(SharedTitle(Entry(kind: .movie, title: "Vidas pasadas", year: 2023, creator: "Celine Song"), addedBy: .guest)))
        state.put(.title(SharedTitle(Entry(kind: .series, title: "The Bear", year: 2022), addedBy: .owner)))
        let book = Entry(kind: .book, title: "Nada", status: .inProgress, creator: "Carmen Laforet", length: 304)
        book.progress = 120
        if let reading = SharedReading(book) { state.put(.reading(.guest, reading)) }
        return PairStore(context: AppDatabase.preview.mainContext, file: nil, state: state)
    }()
}
