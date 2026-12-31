import Foundation

/// Los dos del espacio «Nosotros»: quien invita y quien acepta la invitación.
enum PairRole: String, Codable, Sendable {
    case owner, guest

    var other: PairRole { self == .owner ? .guest : .owner }
}

/// Una peli, serie u obra en directo de la lista conjunta. Es una copia de la ficha: no apunta a la biblioteca de nadie.
struct SharedTitle: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var kind: MediaKind
    var title: String
    var originalTitle = ""
    var year: Int?
    var creator = ""
    var genres: [String] = []
    var synopsis = ""
    var coverURL: URL?
    var externalSource: String?
    var externalID: String?
    var length: Int?
    var seasons: Int?
    var publicRating: Double?
    var addedBy: PairRole
    var addedAt = Date.now
    /// Cuándo la visteis juntos. `nil` mientras está pendiente.
    var watchedAt: Date?
    /// Si los dos la cambian a la vez, gana lo último.
    var updatedAt = Date.now

    init(_ entry: Entry, addedBy: PairRole) {
        // Con la ficha del catálogo como identificador, si la añadís los dos a la vez no sale repetida.
        if let source = entry.externalSource, let externalID = entry.externalID {
            id = "\(source)-\(entry.kindRaw)-\(externalID)"
        } else {
            id = UUID().uuidString
        }
        kind = entry.kind
        title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        originalTitle = entry.originalTitle
        year = entry.year
        creator = entry.creator
        genres = entry.genres
        synopsis = String(entry.synopsis.prefix(2000))
        coverURL = entry.coverURL
        externalSource = entry.externalSource
        externalID = entry.externalID
        length = entry.length
        seasons = entry.seasons
        publicRating = entry.publicRating
        self.addedBy = addedBy
    }

    /// Una obra nueva para la biblioteca, con la misma ficha.
    func makeEntry() -> Entry {
        let entry = Entry(
            kind: kind, title: title, originalTitle: originalTitle, year: year, creator: creator, genres: genres, synopsis: synopsis,
            coverURL: coverURL, externalSource: externalSource, externalID: externalID, length: length, seasons: seasons
        )
        entry.publicRating = publicRating
        return entry
    }
}

/// Un libro que uno está leyendo o ha terminado. No lleva reseña ni fechas.
struct SharedReading: Codable, Equatable, Identifiable, Sendable {
    /// El de la obra en la biblioteca de quien lo lee.
    var id: String
    var title: String
    var author: String
    var coverURL: URL?
    var externalSource: String?
    var externalID: String?
    var isbn: String?
    var length: Int?
    var progress: Int?
    var isFinished: Bool
    var rating: Int?

    /// `nil` si es un libro pendiente o abandonado, que no se comparten.
    init?(_ entry: Entry) {
        guard entry.kind == .book, entry.status == .inProgress || entry.status == .finished else { return nil }
        id = entry.id.uuidString
        title = entry.title
        author = entry.creator
        coverURL = entry.coverURL
        externalSource = entry.externalSource
        externalID = entry.externalID
        isbn = entry.isbn
        length = entry.length
        isFinished = entry.status == .finished
        progress = isFinished ? nil : entry.progress
        rating = isFinished ? entry.rating : nil
    }
}

/// Lo que se comparte. Cada caso es un registro con su nombre.
enum PairItem: Codable, Equatable, Sendable {
    case member(PairRole, name: String, sharesBooks: Bool)
    case title(SharedTitle)
    case reading(PairRole, SharedReading)
    /// La nota que cada uno le pone a algo que visteis juntos.
    case score(PairRole, titleID: String, rating: Int)

    var recordName: String {
        switch self {
        case .member(let role, _, _): "member.\(role.rawValue)"
        case .title(let title): Self.titleName(title.id)
        case .reading(let role, let reading): "reading.\(role.rawValue).\(reading.id)"
        case .score(let role, let titleID, _): Self.scoreName(role, titleID)
        }
    }

    static func titleName(_ id: String) -> String { "title.\(id)" }
    static func scoreName(_ role: PairRole, _ titleID: String) -> String { "score.\(role.rawValue).\(titleID)" }

    /// Para que gane lo último en la lista, que es de los dos. Lo de cada uno solo lo cambia su dueño.
    var stamp: Int {
        if case .title(let title) = self { Int(title.updatedAt.timeIntervalSince1970 * 1000) } else { 0 }
    }

    /// De quién es. Las obras de la lista son de los dos.
    var author: PairRole? {
        switch self {
        case .member(let role, _, _), .reading(let role, _), .score(let role, _, _): role
        case .title: nil
        }
    }
}
