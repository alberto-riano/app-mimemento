import Foundation

/// La copia local del espacio «Nosotros» y lo que falta por subir. No sabe nada del servidor: así se puede probar sin dos cuentas.
/// Va en un archivo aparte de la biblioteca, que no cambia.
struct PairState: Codable, Equatable {
    struct Stored: Codable, Equatable {
        var item: PairItem
        /// La última versión que conocemos del servidor. `nil` si aún no se ha subido.
        var version: Int?
        var needsUpload = false
    }

    var role: PairRole
    var pairID: String
    /// Hasta dónde hemos recibido.
    private(set) var cursor = 0
    /// Hasta recibirlo todo por primera vez no se publica nada.
    private(set) var isLoading = true
    /// Recuperando un espacio en el que ya estabas, tras reinstalar la app: lo que visteis juntos no se vuelve a apuntar en la biblioteca.
    private(set) var isRecovering = false
    private(set) var records: [String: Stored] = [:]
    private(set) var pendingDeletes: Set<String> = []
    /// Obras vistas juntos que ya están apuntadas en esta biblioteca. Si luego se borran de ella, no vuelven.
    private(set) var appliedWatched: Set<String> = []

    init(role: PairRole, pairID: String) {
        self.role = role
        self.pairID = pairID
    }

    // MARK: Lo que se ve

    func name(of role: PairRole) -> String? {
        guard case .member(_, let name, _) = records["member.\(role.rawValue)"]?.item else { return nil }
        return name
    }

    /// Va en el servidor con tu nombre, para que siga igual al reinstalar la app.
    var sharesBooks: Bool {
        guard case .member(_, _, let shares) = records["member.\(role.rawValue)"]?.item else { return false }
        return shares
    }

    var partnerName: String? { name(of: role.other) }

    var titles: [SharedTitle] {
        records.values.compactMap { if case .title(let title) = $0.item { title } else { nil } }
    }

    /// Lo último que se añadió, primero.
    var pendingTitles: [SharedTitle] { titles.filter { $0.watchedAt == nil }.sorted { $0.addedAt > $1.addedAt } }

    var watchedTitles: [SharedTitle] {
        titles.filter { $0.watchedAt != nil }.sorted { ($0.watchedAt ?? .distantPast, $0.id) > ($1.watchedAt ?? .distantPast, $1.id) }
    }

    func title(id: String) -> SharedTitle? {
        guard case .title(let title) = records[PairItem.titleName(id)]?.item else { return nil }
        return title
    }

    func score(of role: PairRole, titleID: String) -> Int? {
        guard case .score(_, _, let rating) = records[PairItem.scoreName(role, titleID)]?.item else { return nil }
        return rating
    }

    func readings(of role: PairRole) -> [SharedReading] {
        records.values.compactMap { if case .reading(role, let reading) = $0.item { reading } else { nil } }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: Cambios hechos aquí

    mutating func put(_ item: PairItem) {
        let name = item.recordName
        guard records[name]?.item != item else { return }
        records[name] = Stored(item: item, version: records[name]?.version, needsUpload: true)
        pendingDeletes.remove(name)
        forgetAppliedIfPending(item)
    }

    mutating func remove(_ name: String) {
        guard records.removeValue(forKey: name) != nil else { return }
        pendingDeletes.insert(name)
        forgetApplied(name)
    }

    mutating func setWatched(_ id: String, on date: Date?) {
        guard var title = title(id: id) else { return }
        title.watchedAt = date
        title.updatedAt = .now
        put(.title(title))
    }

    mutating func markApplied(_ id: String) { appliedWatched.insert(id) }

    var unappliedWatched: [SharedTitle] { watchedTitles.filter { !appliedWatched.contains($0.id) } }

    /// Pone al día lo que sale de la biblioteca: los libros en curso o terminados y la nota de lo que visteis juntos.
    mutating func publish(_ library: PairLibrary) {
        guard !isLoading else { return }
        var wanted: [PairItem] = []
        if sharesBooks { wanted += library.entries.compactMap(SharedReading.init).map { .reading(role, $0) } }
        for title in watchedTitles {
            if let rating = library.entry(for: title)?.rating { wanted.append(.score(role, titleID: title.id, rating: rating)) }
        }
        let names = Set(wanted.map(\.recordName))
        for (name, stored) in records where stored.item.author == role && !names.contains(name) {
            if case .member = stored.item { continue }
            remove(name)
        }
        wanted.forEach { put($0) }
    }

    // MARK: Cambios que van y vienen

    var hasChanges: Bool { !pendingDeletes.isEmpty || records.values.contains(where: \.needsUpload) }

    /// Una tanda de lo que falta por subir.
    func outgoing(limit: Int) -> (items: [Stored], deletes: [String]) {
        (Array(records.values.filter(\.needsUpload).prefix(limit)), Array(pendingDeletes.prefix(limit)))
    }

    mutating func received(upTo cursor: Int) { self.cursor = cursor }

    /// Ha llegado todo por primera vez. Si ya estaba tu nombre, es que vuelves a un espacio en el que ya estabas.
    mutating func didLoad(name: String, sharesBooks: Bool) {
        isLoading = false
        if self.name(of: role) == nil { put(.member(role, name: name, sharesBooks: sharesBooks)) } else { isRecovering = true }
    }

    mutating func didRecover() { isRecovering = false }

    mutating func receive(_ item: PairItem, version: Int?) {
        let name = item.recordName
        guard !pendingDeletes.contains(name) else { return }
        if var local = records[name], local.needsUpload, keepsLocal(local.item, over: item) {
            local.version = version
            records[name] = local
        } else {
            records[name] = Stored(item: item, version: version)
            forgetAppliedIfPending(item)
        }
    }

    /// Lo tuyo manda siempre; en la lista conjunta gana lo último.
    private func keepsLocal(_ local: PairItem, over remote: PairItem) -> Bool {
        if case .title(let mine) = local, case .title(let theirs) = remote { return mine.updatedAt >= theirs.updatedAt }
        return local.author == role
    }

    mutating func receiveDeletion(_ name: String) {
        pendingDeletes.remove(name)
        // Algo tuyo sin subir sigue haciendo falta: se vuelve a crear.
        if let local = records[name], local.needsUpload, local.item.author == role {
            records[name]?.version = nil
        } else {
            records[name] = nil
            forgetApplied(name)
        }
    }

    mutating func didUpload(_ item: PairItem, version: Int?) {
        let name = item.recordName
        guard var local = records[name] else { return }
        local.version = version
        // Si ha cambiado mientras subía, queda pendiente.
        if local.item == item { local.needsUpload = false }
        records[name] = local
    }

    mutating func didDelete(_ name: String) { pendingDeletes.remove(name) }

    /// El registro ya no está en el servidor: se sube como nuevo si aún hace falta.
    mutating func uploadedMissing(_ name: String) {
        guard let local = records[name] else { return }
        if case .title(let title) = local.item, title.watchedAt == nil {
            records[name] = nil
        } else {
            records[name]?.version = nil
        }
    }

    private mutating func forgetAppliedIfPending(_ item: PairItem) {
        if case .title(let title) = item, title.watchedAt == nil { appliedWatched.remove(title.id) }
    }

    private mutating func forgetApplied(_ name: String) {
        if name.hasPrefix("title.") { appliedWatched.remove(String(name.dropFirst("title.".count))) }
    }
}
