import Foundation

/// Películas y series de The Movie Database, en español de España.
/// Acepta la API Key (v3) o el token de lectura (v4), que va en la cabecera.
struct TMDBClient {
    let apiKey: String
    static let source = "tmdb"
    private let base = URL(string: "https://api.themoviedb.org/3")!

    func search(_ query: String, kind: MediaKind) async throws -> [SearchResult] {
        let path = kind == .series ? "search/tv" : "search/movie"
        let data = try await get(path, ["query": query, "include_adult": "false"])
        return try Self.parseSearch(data, kind: kind)
    }

    func details(_ result: SearchResult) async throws -> SearchResult {
        let path = result.kind == .series ? "tv/\(result.externalID)" : "movie/\(result.externalID)"
        let data = try await get(path, ["append_to_response": "credits"])
        return try Self.parseDetails(data, into: result)
    }

    /// Plataformas donde se puede ver en España. `nil` si no está en ninguna.
    func watchOptions(kind: MediaKind, id: String) async throws -> WatchOptions? {
        let path = kind == .series ? "tv/\(id)/watch/providers" : "movie/\(id)/watch/providers"
        return try WatchOptions.parse(try await get(path, [:]))
    }

    private func get(_ path: String, _ parameters: [String: String]) async throws -> Data {
        guard !apiKey.isEmpty else { throw CatalogError.missingTMDBKey }
        var components = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)!
        var items = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "language", value: "es-ES"))
        let usesToken = apiKey.count > 40 // el token v4 es un JWT largo; la clave v3 tiene 32 caracteres
        if !usesToken { items.append(URLQueryItem(name: "api_key", value: apiKey)) }
        components.queryItems = items
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if usesToken { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        return try await Catalog.get(request)
    }

    static func imageURL(_ path: String?, size: String = "w500") -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(path)")
    }

    // MARK: Respuestas

    private struct SearchPage: Decodable { let results: [Item] }

    private struct Item: Decodable {
        let id: Int
        let title: String?
        let name: String?
        let original_title: String?
        let original_name: String?
        let release_date: String?
        let first_air_date: String?
        let overview: String?
        let poster_path: String?
        let vote_average: Double?
        let vote_count: Int?
    }

    private struct Details: Decodable {
        struct Named: Decodable { let name: String }
        struct Crew: Decodable { let name: String; let job: String? }
        struct Credits: Decodable { let crew: [Crew] }
        let overview: String?
        let runtime: Int?
        let episode_run_time: [Int]?
        let number_of_seasons: Int?
        let genres: [Named]?
        let created_by: [Named]?
        let credits: Credits?
        let poster_path: String?
        let vote_average: Double?
        let vote_count: Int?
    }

    /// Sin votos TMDB devuelve un 0, que no es una nota.
    private static func rating(_ average: Double?, votes: Int?) -> Double? {
        guard let average, let votes, votes > 0 else { return nil }
        return average
    }

    static func parseSearch(_ data: Data, kind: MediaKind) throws -> [SearchResult] {
        try JSONDecoder().decode(SearchPage.self, from: data).results.compactMap { item in
            guard let title = item.title ?? item.name, !title.isEmpty else { return nil }
            return SearchResult(
                kind: kind,
                source: source,
                externalID: String(item.id),
                title: title,
                originalTitle: item.original_title ?? item.original_name ?? "",
                year: Catalog.year(from: item.release_date ?? item.first_air_date),
                synopsis: item.overview ?? "",
                coverURL: imageURL(item.poster_path),
                publicRating: rating(item.vote_average, votes: item.vote_count)
            )
        }
    }

    static func parseDetails(_ data: Data, into result: SearchResult) throws -> SearchResult {
        let details = try JSONDecoder().decode(Details.self, from: data)
        var result = result
        if let overview = details.overview, !overview.isEmpty { result.synopsis = overview }
        result.genres = details.genres?.map(\.name) ?? result.genres
        result.coverURL = imageURL(details.poster_path) ?? result.coverURL
        result.publicRating = rating(details.vote_average, votes: details.vote_count) ?? result.publicRating
        switch result.kind {
        case .series:
            result.creator = details.created_by?.map(\.name).prefix(3).joined(separator: ", ") ?? ""
            result.seasons = details.number_of_seasons
            result.length = details.episode_run_time?.first
        default:
            let directors = details.credits?.crew.filter { $0.job == "Director" }.map(\.name) ?? []
            result.creator = directors.prefix(3).joined(separator: ", ")
            result.length = details.runtime.flatMap { $0 > 0 ? $0 : nil }
        }
        return result
    }
}
