import Foundation
import NaturalLanguage

/// Portadas de Apple Books España: son las oficiales de la editorial. No necesita clave.
struct AppleBooksClient {
    struct Book: Equatable {
        var title: String
        var author: String
        var coverURL: URL
        /// Según el idioma de la sinopsis: Apple no dice el del libro.
        var isSpanish: Bool
    }

    func search(title: String, author: String) async throws -> [Book] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: "\(title) \(author)".trimmingCharacters(in: .whitespaces)),
            URLQueryItem(name: "country", value: "ES"),
            URLQueryItem(name: "media", value: "ebook"),
            URLQueryItem(name: "limit", value: "25"),
        ]
        return try Self.parse(try await Catalog.get(URLRequest(url: components.url!)))
    }

    /// El libro con ese título y ese autor. Sin autor no se busca: hay demasiados libros que se llaman igual.
    func findBook(title: String, author: String) async throws -> Book? {
        guard !author.isEmpty else { return nil }
        return Self.best(try await search(title: title, author: author), title: title, author: author)
    }

    /// La tienda española mezcla traducciones con el mismo título: «Patria» sale también en italiano, alemán o francés.
    /// Va primero la edición en español, y dentro de ella la del título exacto, antes que «Patria (novela gráfica)».
    static func best(_ books: [Book], title: String, author: String) -> Book? {
        let matches = books.filter { BookMatch.isSameTitle($0.title, title) && BookMatch.isSameAuthor($0.author, author) }
        let spanish = matches.filter(\.isSpanish)
        return spanish.first { BookMatch.isExactTitle($0.title, title) } ?? spanish.first
            ?? matches.first { BookMatch.isExactTitle($0.title, title) } ?? matches.first
    }

    // MARK: Respuestas

    private struct Page: Decodable { let results: [Item] }

    private struct Item: Decodable {
        let trackName: String?
        let artistName: String?
        let artworkUrl100: String?
        let description: String?
    }

    static func parse(_ data: Data) throws -> [Book] {
        try JSONDecoder().decode(Page.self, from: data).results.compactMap { item in
            guard let title = item.trackName, let artwork = item.artworkUrl100, let url = coverURL(artwork) else { return nil }
            return Book(title: title, author: item.artistName ?? "", coverURL: url, isSpanish: isSpanish(item.description ?? ""))
        }
    }

    static func isSpanish(_ synopsis: String) -> Bool {
        let text = synopsis.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return NLLanguageRecognizer.dominantLanguage(for: text) == .spanish
    }

    /// Apple da una miniatura «…/100x100bb.jpg», pero sirve la misma imagen al tamaño que se pida, sin deformarla.
    static func coverURL(_ artwork: String) -> URL? {
        URL(string: artwork.replacingOccurrences(of: #"/\d+x\d+bb"#, with: "/600x900bb", options: .regularExpression))
    }
}
