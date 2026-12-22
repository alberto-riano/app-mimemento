import Foundation
import SwiftData

/// Un libro del CSV que exporta Goodreads.
struct GoodreadsBook: Equatable {
    var goodreadsID: String?
    var title: String
    var author: String
    var isbn: String?
    var pages: Int?
    var year: Int?
    var status: WatchStatus
    var rating: Int?
    var review: String
    var isFavorite: Bool
    var addedAt: Date?
    var finishedAt: Date?

    @MainActor
    func makeEntry() -> Entry {
        let entry = Entry(kind: .book, title: title, status: status, year: year, creator: author, length: pages)
        entry.goodreadsID = goodreadsID
        entry.isbn = isbn
        entry.rating = rating
        entry.review = review
        entry.isFavorite = isFavorite
        // Goodreads no exporta cuándo se empezó, y la fecha de lectura puede faltar: se dejan vacías en vez de inventarlas.
        entry.finishedAt = finishedAt
        if let addedAt { entry.addedAt = addedAt }
        return entry
    }
}

/// Importa la biblioteca de Goodreads desde el CSV de goodreads.com/review/import.
struct GoodreadsImport {
    let books: [GoodreadsBook]

    enum ImportError: LocalizedError {
        case notGoodreads

        var errorDescription: String? {
            "Esto no parece la exportación de Goodreads. Copia todo el contenido del CSV que se descarga de su web, incluida la primera línea, la de los nombres de las columnas."
        }
    }

    init(_ data: Data) throws {
        try self.init(text: String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? "")
    }

    init(text: String) throws {
        // Al copiar puede colarse una línea vacía delante.
        var text = text.trimmingCharacters(in: .newlines)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let rows = CSV.rows(text)
        // Las columnas se buscan por nombre porque Goodreads ha ido quitando algunas.
        let header = (rows.first ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
        let columns = Dictionary(zip(header, header.indices), uniquingKeysWith: { first, _ in first })
        guard columns["Title"] != nil, columns["Exclusive Shelf"] != nil else { throw ImportError.notGoodreads }
        books = rows.dropFirst().compactMap { row in
            Self.book { name in
                guard let index = columns[name], index < row.count else { return "" }
                return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    func count(_ status: WatchStatus) -> Int { books.filter { $0.status == status }.count }

    /// Los libros que no están ya en la biblioteca: por identificador de Goodreads, por ISBN o por título y autor.
    @MainActor
    func newBooks(in context: ModelContext) throws -> [GoodreadsBook] {
        let kind = MediaKind.book.rawValue
        let existing = try context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.kindRaw == kind }))
        let isbns = Set(existing.compactMap(\.isbn))
        let titles = Set(existing.map { Self.matchKey(title: $0.title, author: $0.creator) })
        var ids = Set(existing.compactMap(\.goodreadsID))
        return books.filter { book in
            if let isbn = book.isbn, isbns.contains(isbn) { return false }
            if titles.contains(Self.matchKey(title: book.title, author: book.author)) { return false }
            guard let id = book.goodreadsID else { return true }
            return ids.insert(id).inserted
        }
    }

    /// Añade los libros nuevos y devuelve cuántos ha añadido.
    @MainActor
    func add(to context: ModelContext) throws -> Int {
        let new = try newBooks(in: context)
        for book in new { context.insert(book.makeEntry()) }
        try context.save()
        return new.count
    }

    // MARK: Lectura de cada fila

    private static func book(_ value: (String) -> String) -> GoodreadsBook? {
        let title = cleanTitle(value("Title"))
        guard !title.isEmpty else { return nil }
        let finishedAt = date(value("Date Read"))
        let stars = Int(value("My Rating")) ?? 0
        let shelves = value("Bookshelves").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let notes = plainText(value("Private Notes"))
        let review = [plainText(value("My Review")), notes.isEmpty ? "" : "Notas privadas: \(notes)"]
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        let id = value("Book Id")
        return GoodreadsBook(
            goodreadsID: id.isEmpty ? nil : id,
            title: title,
            author: collapseSpaces(value("Author")),
            isbn: isbn(value("ISBN13")) ?? isbn(value("ISBN")),
            pages: Int(value("Number of Pages")).flatMap { $0 > 0 ? $0 : nil },
            year: Int(value("Original Publication Year")) ?? Int(value("Year Published")),
            status: status(shelf: value("Exclusive Shelf"), wasRead: finishedAt != nil),
            // De 1 a 5 estrellas a nota de 2 a 10. El 0 es sin puntuar.
            rating: (1...5).contains(stars) ? stars * 2 : nil,
            review: review,
            isFavorite: shelves.contains { ["favorites", "favourites", "favoritos"].contains($0.lowercased()) },
            addedAt: date(value("Date Added")),
            finishedAt: finishedAt
        )
    }

    /// Además de las tres estanterías de siempre, cada uno puede crear las suyas.
    static func status(shelf: String, wasRead: Bool) -> WatchStatus {
        switch shelf.lowercased() {
        case "read": .finished
        case "currently-reading": .inProgress
        case "to-read": .pending
        case "did-not-finish", "dnf", "abandoned", "abandonado", "abandonados": .abandoned
        default: wasRead ? .finished : .pending
        }
    }

    /// Quita la serie del final: «El imperio final (Nacidos de la bruma, #1)» queda en «El imperio final».
    static func cleanTitle(_ title: String) -> String {
        let title = collapseSpaces(title)
        let clean = title.replacingOccurrences(of: #"\s*\([^()]*#[^()]*\)$"#, with: "", options: .regularExpression)
        return clean.isEmpty ? title : clean
    }

    /// Goodreads escribe el ISBN como ="9788498387087" para que Excel no lo convierta en número.
    static func isbn(_ text: String) -> String? {
        let isbn = text.uppercased().filter { ("0"..."9").contains($0) || $0 == "X" }
        return isbn.count == 13 || isbn.count == 10 ? isbn : nil
    }

    /// Goodreads escribe 2023/12/27, pero Numbers y Excel lo cambian a 27/12/2023 (o al revés, si están en inglés).
    /// A mediodía, para que un cambio de zona horaria no mueva el día.
    static func date(_ text: String) -> Date? {
        var parts = text.split { $0 == "/" || $0 == "-" }.compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        if parts[0] < 1000 {
            parts.reverse()
            if parts[0] < 100 { parts[0] += 2000 }
            if parts[1] > 12 { parts.swapAt(1, 2) }
        }
        guard parts[0] > 1000, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// Las reseñas traen etiquetas HTML.
    static func plainText(_ html: String) -> String {
        var text = html
            .replacingOccurrences(of: #"<br\s*/?>|</p>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"</?[a-zA-Z][^>]*>"#, with: "", options: .regularExpression)
        for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Título y primer autor, sin mayúsculas, tildes ni signos.
    static func matchKey(title: String, author: String) -> String {
        let author = author.split(separator: ",").first.map(String.init) ?? ""
        return [cleanTitle(title), author]
            .map { LibraryService.normalize($0).filter { $0.isLetter || $0.isNumber } }
            .joined(separator: "|")
    }

    private static func collapseSpaces(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
