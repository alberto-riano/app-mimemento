import Foundation

/// Libros de Open Library. No necesita clave.
struct OpenLibraryClient {
    static let source = "openlibrary"

    func search(_ query: String) async throws -> [SearchResult] {
        var components = URLComponents(string: "https://openlibrary.org/search.json")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "fields", value: "key,title,author_name,first_publish_year,cover_i,number_of_pages_median,subject"),
            URLQueryItem(name: "lang", value: "es"),
            URLQueryItem(name: "limit", value: "25"),
        ]
        return try Self.parseSearch(try await Catalog.get(Self.request(components.url!)))
    }

    /// Añade la sinopsis, que solo está en la ficha de la obra.
    func details(_ result: SearchResult) async throws -> SearchResult {
        let url = URL(string: "https://openlibrary.org\(result.externalID).json")!
        return try Self.parseWork(try await Catalog.get(Self.request(url)), into: result)
    }

    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        // Open Library pide identificar la app para no limitarla.
        request.setValue("MiMemento/1.0 (app iOS personal)", forHTTPHeaderField: "User-Agent")
        return request
    }

    static func coverURL(_ id: Int?) -> URL? {
        guard let id, id > 0 else { return nil }
        return URL(string: "https://covers.openlibrary.org/b/id/\(id)-L.jpg")
    }

    // MARK: Respuestas

    private struct SearchPage: Decodable { let docs: [Doc] }

    private struct Doc: Decodable {
        let key: String
        let title: String?
        let author_name: [String]?
        let first_publish_year: Int?
        let cover_i: Int?
        let number_of_pages_median: Int?
        let subject: [String]?
    }

    private struct Work: Decodable {
        let description: Text?

        /// Viene como texto o como `{ "type": …, "value": … }`.
        enum Text: Decodable {
            case plain(String)

            var value: String { switch self { case .plain(let text): text } }

            init(from decoder: Decoder) throws {
                if let text = try? decoder.singleValueContainer().decode(String.self) {
                    self = .plain(text)
                } else {
                    struct Typed: Decodable { let value: String }
                    self = .plain(try Typed(from: decoder).value)
                }
            }
        }
    }

    static func parseSearch(_ data: Data) throws -> [SearchResult] {
        try JSONDecoder().decode(SearchPage.self, from: data).docs.compactMap { doc in
            guard let title = doc.title, !title.isEmpty else { return nil }
            return SearchResult(
                kind: .book,
                source: source,
                externalID: doc.key,
                title: title,
                year: doc.first_publish_year,
                creator: doc.author_name?.prefix(2).joined(separator: ", ") ?? "",
                genres: Array((doc.subject ?? []).prefix(3)),
                coverURL: coverURL(doc.cover_i),
                length: doc.number_of_pages_median
            )
        }
    }

    static func parseWork(_ data: Data, into result: SearchResult) throws -> SearchResult {
        var result = result
        if let description = try JSONDecoder().decode(Work.self, from: data).description?.value {
            // Quita los enlaces y notas de fuente que Open Library añade al final.
            let text = description.components(separatedBy: "\n----------").first ?? description
            result.synopsis = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }
}
