import Foundation

/// Una obra encontrada en un catálogo (TMDB u Open Library), antes de guardarla en la biblioteca.
struct SearchResult: Identifiable, Hashable, Sendable {
    var kind: MediaKind
    var source: String
    var externalID: String
    var title: String
    var originalTitle: String = ""
    var year: Int?
    var creator: String = ""
    var genres: [String] = []
    var synopsis: String = ""
    var coverURL: URL?
    var length: Int?
    var seasons: Int?
    /// Media de los usuarios del catálogo, de 0 a 10.
    var publicRating: Double?

    var id: String { "\(source):\(externalID)" }

    var subtitle: String {
        [year.map(String.init), creator.isEmpty ? nil : creator].compactMap { $0 }.joined(separator: " · ")
    }

    func makeEntry(status: WatchStatus = .pending) -> Entry {
        let entry = Entry(
            kind: kind,
            title: title,
            status: status,
            originalTitle: originalTitle == title ? "" : originalTitle,
            year: year,
            creator: creator,
            genres: genres,
            synopsis: synopsis,
            coverURL: coverURL,
            externalSource: source,
            externalID: externalID,
            length: length,
            seasons: seasons
        )
        entry.publicRating = publicRating
        return entry
    }
}

enum CatalogError: LocalizedError {
    case missingTMDBKey
    case badResponse(Int)

    var errorDescription: String? {
        switch self {
        case .missingTMDBKey: "Falta la clave de TMDB. Añádela en Estadísticas > Ajustes para buscar películas y series."
        case .badResponse(401): "TMDB no acepta la clave. Revísala en Estadísticas > Ajustes."
        case .badResponse(let code): "El catálogo respondió con un error (\(code)). Prueba otra vez en un rato."
        }
    }
}

/// Busca en el catálogo que toca según el tipo.
enum Catalog {
    static func search(_ query: String, kind: MediaKind) async throws -> [SearchResult] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        switch kind {
        case .movie, .series: return try await TMDBClient(apiKey: AppSettings.tmdbKey).search(query, kind: kind)
        case .book: return try await OpenLibraryClient().search(query)
        case .theater, .musical: return []
        }
    }

    /// Completa la ficha (dirección, duración, sinopsis…) que la búsqueda no trae.
    static func details(_ result: SearchResult) async throws -> SearchResult {
        switch result.kind {
        case .movie, .series: return try await TMDBClient(apiKey: AppSettings.tmdbKey).details(result)
        case .book:
            var full = try await OpenLibraryClient().details(result)
            // Si Apple Books no responde, se queda la de Open Library.
            if let book = try? await AppleBooksClient().findBook(title: result.title, author: result.creator), book.isSpanish || full.coverURL == nil {
                full.coverURL = book.coverURL
            }
            return full
        case .theater, .musical: return result
        }
    }

    static func year(from date: String?) -> Int? {
        guard let date, date.count >= 4 else { return nil }
        return Int(date.prefix(4))
    }

    static func get(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw CatalogError.badResponse(code) }
        return data
    }
}
