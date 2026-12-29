import Foundation
import SwiftData

/// Tipo de obra. Se guarda como texto (`Entry.kindRaw`) para poder añadir tipos sin migrar la base de datos.
enum MediaKind: String, Codable, CaseIterable, Identifiable {
    case movie, series, book, theater, musical

    var id: String { rawValue }

    var name: String {
        switch self {
        case .movie: "Película"
        case .series: "Serie"
        case .book: "Libro"
        case .theater: "Teatro"
        case .musical: "Musical"
        }
    }

    var pluralName: String {
        switch self {
        case .movie: "Películas"
        case .series: "Series"
        case .book: "Libros"
        case .theater: "Teatro"
        case .musical: "Musicales"
        }
    }

    var symbol: String {
        switch self {
        case .movie: "film"
        case .series: "tv"
        case .book: "book.closed"
        case .theater: "theatermasks"
        case .musical: "music.mic"
        }
    }

    /// Obras que se ven en directo: no tienen buscador y se apuntan a mano con sala y fecha.
    var isLive: Bool { self == .theater || self == .musical }

    /// Quién firma la obra, según el tipo.
    var creatorLabel: String {
        switch self {
        case .movie: "Dirección"
        case .series: "Creación"
        case .book: "Autor"
        case .theater, .musical: "Compañía o dirección"
        }
    }

    /// Unidad de `Entry.length`.
    var lengthLabel: String? {
        switch self {
        case .movie, .theater, .musical: "Duración (min)"
        case .book: "Páginas"
        case .series: nil
        }
    }

    var statuses: [WatchStatus] {
        isLive ? [.pending, .finished] : WatchStatus.allCases
    }
}

enum WatchStatus: String, Codable, CaseIterable, Identifiable {
    case pending, inProgress, finished, abandoned

    var id: String { rawValue }

    func title(for kind: MediaKind) -> String {
        switch self {
        case .pending: kind.isLive ? "Quiero ir" : "Pendiente"
        case .inProgress: kind == .book ? "Leyendo" : "Viendo"
        case .finished: kind == .book ? "Leído" : "Visto"
        case .abandoned: "Abandonado"
        }
    }

    /// Título de sección en la biblioteca, que mezcla tipos.
    var sectionTitle: String {
        switch self {
        case .pending: "Pendientes"
        case .inProgress: "En curso"
        case .finished: "Terminados"
        case .abandoned: "Abandonados"
        }
    }

    var symbol: String {
        switch self {
        case .pending: "bookmark"
        case .inProgress: "play.circle"
        case .finished: "checkmark.circle"
        case .abandoned: "xmark.circle"
        }
    }
}

/// Una película, serie, libro u obra en directo de la biblioteca.
@Model
final class Entry {
    @Attribute(.unique) var id: UUID
    var kindRaw: String
    var statusRaw: String

    // Ficha
    var title: String
    var originalTitle: String
    var year: Int?
    var creator: String
    var genres: [String]
    var synopsis: String
    var coverURL: URL?
    /// La portada ya se ha comprobado o la has elegido tú: la búsqueda automática no la toca.
    var isCoverChecked: Bool = false
    /// Origen de la ficha («tmdb» u «openlibrary») e identificador allí. Evita añadir dos veces la misma obra.
    var externalSource: String?
    var externalID: String?
    /// Para buscar la portada de la edición exacta de un libro.
    var isbn: String?
    /// Identificador en Goodreads de los libros importados. Evita duplicarlos al repetir la importación.
    var goodreadsID: String?
    /// Minutos (películas y directo) o páginas (libros).
    var length: Int?
    var seasons: Int?

    // Lo tuyo
    /// De 1 a 10, como en Filmaffinity. `nil` es sin puntuar.
    var rating: Int?
    var review: String
    var isFavorite: Bool
    var addedAt: Date
    var startedAt: Date?
    var finishedAt: Date?
    /// Por dónde vas: página o temporada.
    var progress: Int?
    /// Quién te la recomendó. `nil` si no es una recomendación y vacío si no consta quién.
    var recommendedBy: String?

    /// Media de los usuarios de TMDB, de 0 a 10.
    var publicRating: Double?

    // En directo
    var venue: String
    var city: String

    init(
        kind: MediaKind,
        title: String,
        status: WatchStatus = .pending,
        originalTitle: String = "",
        year: Int? = nil,
        creator: String = "",
        genres: [String] = [],
        synopsis: String = "",
        coverURL: URL? = nil,
        externalSource: String? = nil,
        externalID: String? = nil,
        length: Int? = nil,
        seasons: Int? = nil
    ) {
        self.id = UUID()
        self.kindRaw = kind.rawValue
        self.statusRaw = status.rawValue
        self.title = title
        self.originalTitle = originalTitle
        self.year = year
        self.creator = creator
        self.genres = genres
        self.synopsis = synopsis
        self.coverURL = coverURL
        self.externalSource = externalSource
        self.externalID = externalID
        self.isbn = nil
        self.goodreadsID = nil
        self.length = length
        self.seasons = seasons
        self.rating = nil
        self.review = ""
        self.isFavorite = false
        self.addedAt = .now
        self.startedAt = nil
        self.finishedAt = nil
        self.progress = nil
        self.recommendedBy = nil
        self.publicRating = nil
        self.venue = ""
        self.city = ""
    }

    var kind: MediaKind {
        get { MediaKind(rawValue: kindRaw) ?? .movie }
        set { kindRaw = newValue.rawValue }
    }

    var status: WatchStatus {
        get { WatchStatus(rawValue: statusRaw) ?? .pending }
        set { setStatus(newValue) }
    }

    /// Cambia el estado y apunta las fechas que faltan: empezar al pasar a «en curso», que aún no tiene final, y terminar al pasar a «visto».
    func setStatus(_ newValue: WatchStatus, on date: Date = .now) {
        statusRaw = newValue.rawValue
        switch newValue {
        case .pending:
            break
        case .inProgress:
            if startedAt == nil { startedAt = date }
            // Si se vuelve a empezar, el final se apuntará al terminar otra vez.
            finishedAt = nil
        case .finished:
            if finishedAt == nil { finishedAt = date }
            if startedAt == nil, !kind.isLive, kind != .movie { startedAt = date }
        case .abandoned:
            break
        }
    }

    /// Pone o quita la nota. Puntuar algo pendiente o en curso lo marca como visto o leído; quitar la nota no lo desmarca.
    func rate(_ score: Int?, on date: Date = .now) {
        rating = score
        if score != nil, status == .pending || status == .inProgress { setStatus(.finished, on: date) }
    }

    /// «2023 · Christopher Nolan»
    var subtitle: String {
        [year.map(String.init), creator.isEmpty ? nil : creator].compactMap { $0 }.joined(separator: " · ")
    }

    /// Fecha que ordena los terminados: cuándo se terminó o, si no consta, cuándo se añadió.
    var sortDate: Date { finishedAt ?? startedAt ?? addedAt }
}
