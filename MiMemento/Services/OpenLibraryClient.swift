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

    /// Ediciones por ISBN, en una sola petición. Las que Open Library no conoce no aparecen.
    func editions(isbns: [String]) async throws -> [String: Edition] {
        var components = URLComponents(string: "https://openlibrary.org/api/books")!
        components.queryItems = [
            URLQueryItem(name: "bibkeys", value: isbns.map { "ISBN:\($0)" }.joined(separator: ",")),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "jscmd", value: "details"),
        ]
        return try Self.parseEditions(try await Catalog.get(Self.request(components.url!)))
    }

    /// Las fichas con ese título. Open Library también devuelve otros tomos, adaptaciones y libros sobre la obra.
    func findBooks(title: String, author: String) async throws -> [SearchResult] {
        var components = URLComponents(string: "https://openlibrary.org/search.json")!
        var items = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "fields", value: "key,title,author_name,first_publish_year,cover_i,number_of_pages_median"),
            URLQueryItem(name: "lang", value: "es"),
            URLQueryItem(name: "limit", value: "5"),
        ]
        if !author.isEmpty { items.append(URLQueryItem(name: "author", value: author)) }
        components.queryItems = items
        return try Self.parseSearch(try await Catalog.get(Self.request(components.url!)))
            .filter { BookMatch.isSameTitle($0.title, title) }
    }

    /// Portadas de todas las ediciones de una obra, con las españolas primero.
    func covers(workID: String) async throws -> [URL] {
        let url = URL(string: "https://openlibrary.org\(workID)/editions.json?limit=100")!
        return try Self.parseEditionCovers(try await Catalog.get(Self.request(url)))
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

    struct Edition: Equatable {
        var coverURL: URL?
        var pages: Int?
        var workID: String?
    }

    private struct EditionItem: Decodable {
        let details: Details?

        struct Details: Decodable {
            let covers: [Int?]?
            let number_of_pages: Int?
            let works: [WorkKey]?
        }

        struct WorkKey: Decodable { let key: String }

        private enum CodingKeys: String, CodingKey { case details }

        /// Los datos los escriben voluntarios: una ficha mal formada no debe estropear el resto.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            details = try? container.decode(Details.self, forKey: .details)
        }
    }

    static func parseEditions(_ data: Data) throws -> [String: Edition] {
        let items = try JSONDecoder().decode([String: EditionItem].self, from: data)
        var editions: [String: Edition] = [:]
        for (key, item) in items {
            guard let details = item.details else { continue }
            // Open Library usa -1 cuando se ha quitado la portada.
            let cover = details.covers?.compactMap { $0 }.first { $0 > 0 }
            editions[key.replacingOccurrences(of: "ISBN:", with: "")] = Edition(
                coverURL: coverURL(cover), pages: details.number_of_pages, workID: details.works?.first?.key
            )
        }
        return editions
    }

    private struct EditionPage: Decodable {
        let entries: [Item]

        /// Como en `EditionItem`, una ficha mal formada se queda vacía.
        struct Item: Decodable {
            let covers: [Int?]
            let isSpanish: Bool

            private struct Language: Decodable { let key: String }
            private enum CodingKeys: String, CodingKey { case covers, languages }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                covers = (try? container.decode([Int?].self, forKey: .covers)) ?? []
                let languages = (try? container.decode([Language].self, forKey: .languages)) ?? []
                isSpanish = languages.contains { $0.key == "/languages/spa" }
            }
        }
    }

    static func parseEditionCovers(_ data: Data) throws -> [URL] {
        let editions = try JSONDecoder().decode(EditionPage.self, from: data).entries
        return (editions.filter(\.isSpanish) + editions.filter { !$0.isSpanish })
            .compactMap { edition in edition.covers.compactMap { coverURL($0) }.first }
    }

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
