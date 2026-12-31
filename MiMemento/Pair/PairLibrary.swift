import Foundation

/// Busca en tu biblioteca las obras de la lista conjunta. Cada uno tiene su ficha, así que se comparan por catálogo o por título.
struct PairLibrary {
    let entries: [Entry]
    private var byCatalog: [String: Entry] = [:]
    private var byTitle: [String: [Entry]] = [:]

    init(_ entries: [Entry]) {
        self.entries = entries
        for entry in entries where entry.kind != .book {
            if let key = Self.catalogKey(entry.kind, entry.externalSource, entry.externalID) { byCatalog[key] = entry }
            byTitle[Self.titleKey(entry.kind, entry.title), default: []].append(entry)
        }
    }

    func entry(for title: SharedTitle) -> Entry? {
        if let key = Self.catalogKey(title.kind, title.externalSource, title.externalID), let entry = byCatalog[key] { return entry }
        return byTitle[Self.titleKey(title.kind, title.title)]?.first { Self.isSame($0, title) }
    }

    static func isSame(_ entry: Entry, _ title: SharedTitle) -> Bool {
        guard entry.kind == title.kind else { return false }
        // Dos fichas del mismo catálogo con distinto número son obras distintas aunque se llamen igual.
        if let mine = entry.externalID, let theirs = title.externalID, entry.externalSource == title.externalSource { return mine == theirs }
        if let mine = entry.year, let theirs = title.year, mine != theirs { return false }
        return titleKey(entry.kind, entry.title) == titleKey(title.kind, title.title)
    }

    private static func catalogKey(_ kind: MediaKind, _ source: String?, _ id: String?) -> String? {
        guard let source, let id else { return nil }
        return "\(kind.rawValue):\(source):\(id)"
    }

    private static func titleKey(_ kind: MediaKind, _ title: String) -> String { "\(kind.rawValue):\(LibraryService.normalize(title))" }
}

/// Los libros de la otra persona, para encontrar los que tenéis en común.
struct PairBooks {
    private var byCatalog: [String: SharedReading] = [:]
    private var byISBN: [String: SharedReading] = [:]
    private var byTitle: [String: [SharedReading]] = [:]

    init(_ readings: [SharedReading]) {
        // Si lo está releyendo, cuenta el terminado.
        for reading in readings.sorted(by: { !$0.isFinished && $1.isFinished }) {
            if let source = reading.externalSource, let id = reading.externalID { byCatalog["\(source):\(id)"] = reading }
            if let isbn = reading.isbn, !isbn.isEmpty { byISBN[isbn] = reading }
            byTitle[BookMatch.titleKey(reading.title), default: []].insert(reading, at: 0)
        }
    }

    func reading(for entry: Entry) -> SharedReading? {
        guard entry.kind == .book else { return nil }
        if let source = entry.externalSource, let id = entry.externalID, let match = byCatalog["\(source):\(id)"] { return match }
        if let isbn = entry.isbn, let match = byISBN[isbn] { return match }
        return byTitle[BookMatch.titleKey(entry.title)]?.first { BookMatch.isSameAuthor($0.author, entry.creator) }
    }
}

/// Un libro que tenéis los dos, con lo que se puede enseñar sin destripar nada.
struct BookComparison: Identifiable {
    enum Stage: Equatable {
        case bothReading
        /// Tú sigues con él: solo se dice que ya lo ha terminado, sin la nota.
        case theyFinished
        case youFinished
        /// Las notas solo se ven aquí, cuando habéis acabado los dos.
        case bothFinished(mine: Int?, theirs: Int?)
    }

    let entry: Entry
    let reading: SharedReading
    let stage: Stage

    var id: UUID { entry.id }

    init(_ entry: Entry, _ reading: SharedReading) {
        self.entry = entry
        self.reading = reading
        stage = switch (entry.status == .finished, reading.isFinished) {
        case (true, true): .bothFinished(mine: entry.rating, theirs: reading.rating)
        case (true, false): .youFinished
        case (false, true): .theyFinished
        case (false, false): .bothReading
        }
    }

    /// Los que estáis leyendo o habéis leído los dos.
    static func all(_ entries: [Entry], _ books: PairBooks) -> [BookComparison] {
        entries.filter { $0.kind == .book && ($0.status == .inProgress || $0.status == .finished) }
            .compactMap { entry in books.reading(for: entry).map { BookComparison(entry, $0) } }
    }
}
