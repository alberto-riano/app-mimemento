import Foundation

/// Algo que has terminado, como lo ven tus amigos: la ficha y tu nota. No lleva reseña ni fechas.
struct ShelfItem: Codable, Equatable, Identifiable, Sendable {
    /// El de la obra en la biblioteca de su dueño.
    var id: String
    var kind: MediaKind
    var title: String
    var creator: String
    var year: Int?
    var coverURL: URL?
    var externalSource: String?
    var externalID: String?
    var isbn: String?
    var rating: Int?

    /// `nil` si no está terminado: lo pendiente, lo que tienes a medias y lo abandonado no se enseñan.
    init?(_ entry: Entry) {
        guard entry.status == .finished else { return nil }
        id = entry.id.uuidString
        kind = entry.kind
        title = String(entry.title.prefix(300))
        creator = String(entry.creator.prefix(200))
        year = entry.year
        coverURL = entry.coverURL.flatMap { $0.absoluteString.count <= 400 ? $0 : nil }
        externalSource = entry.externalSource
        externalID = entry.externalID
        isbn = entry.isbn
        rating = entry.rating
    }

    var section: LibrarySection { kind == .book ? .books : .screen }

    var subtitle: String { [year.map(String.init), creator.isEmpty ? nil : creator].compactMap { $0 }.joined(separator: " · ") }

    /// Solo se cargan portadas de los catálogos: una dirección cualquiera le diría a su dueño quién mira y desde dónde.
    var trustedCoverURL: URL? {
        guard let coverURL, coverURL.scheme == "https", let host = coverURL.host()?.lowercased() else { return nil }
        let isCatalog = host == "image.tmdb.org" || host == "covers.openlibrary.org" || host.hasSuffix(".mzstatic.com")
        return isCatalog ? coverURL : nil
    }

    /// Todo lo que se enseña de una biblioteca, según lo que su dueño haya elegido.
    static func all(_ entries: [Entry], sharing profile: Me.Profile) -> [String: ShelfItem] {
        let items = entries.compactMap(ShelfItem.init).filter { $0.section == .books ? profile.sharesBooks : profile.sharesScreen }
        return Dictionary(items.map { ($0.id, $0) }) { $1 }
    }
}

/// Lo que enseña alguien a quien sigues.
struct FriendShelf: Equatable, Sendable {
    var sharesBooks = true
    var sharesScreen = true
    var items: [ShelfItem] = []

    /// Lo mejor puntuado primero, y lo que no tiene nota al final.
    func items(in section: LibrarySection) -> [ShelfItem] {
        items.filter { $0.section == section }.sorted {
            $0.rating == $1.rating ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : ($0.rating ?? 0) > ($1.rating ?? 0)
        }
    }

    func shares(_ section: LibrarySection) -> Bool { section == .books ? sharesBooks : sharesScreen }
}

/// Busca en tu biblioteca lo que enseña un amigo, para poner las dos notas juntas.
struct FriendMatcher {
    private var byCatalog: [String: Entry] = [:]
    private var byISBN: [String: Entry] = [:]
    private var byTitle: [String: [Entry]] = [:]

    init(_ entries: [Entry]) {
        for entry in entries where entry.status == .finished {
            if let key = Self.catalogKey(entry.kind, entry.externalSource, entry.externalID) { byCatalog[key] = entry }
            if let isbn = entry.isbn, !isbn.isEmpty { byISBN[isbn] = entry }
            byTitle[Self.titleKey(entry.kind, entry.title), default: []].append(entry)
        }
    }

    func entry(for item: ShelfItem) -> Entry? {
        if let key = Self.catalogKey(item.kind, item.externalSource, item.externalID), let entry = byCatalog[key] { return entry }
        if let isbn = item.isbn, let entry = byISBN[isbn] { return entry }
        return byTitle[Self.titleKey(item.kind, item.title)]?.first { entry in
            if item.kind == .book { return BookMatch.isSameAuthor(entry.creator, item.creator) }
            // Dos fichas del mismo catálogo con distinto número son obras distintas aunque se llamen igual.
            if let mine = entry.externalID, let theirs = item.externalID, entry.externalSource == item.externalSource { return mine == theirs }
            if let mine = entry.year, let theirs = item.year { return mine == theirs }
            return true
        }
    }

    private static func catalogKey(_ kind: MediaKind, _ source: String?, _ id: String?) -> String? {
        guard let source, let id else { return nil }
        return "\(kind.rawValue):\(source):\(id)"
    }

    private static func titleKey(_ kind: MediaKind, _ title: String) -> String {
        "\(kind.rawValue):\(kind == .book ? BookMatch.titleKey(title) : LibraryService.normalize(title))"
    }
}
