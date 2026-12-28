import Foundation
import Observation
import SwiftData

/// Busca las portadas de los libros que no tienen, revisa las que nadie ha comprobado y completa las páginas que falten.
/// Primero mira en Apple Books y, si no está, en Open Library, descartando lo que no parezca una portada.
/// Va guardando lo que encuentra: si se corta, al repetir sigue con los que queden.
@MainActor
@Observable
final class CoverFinder {
    static let shared = CoverFinder()

    private let apple = AppleBooksClient()
    private let openLibrary = OpenLibraryClient()

    private(set) var isRunning = false
    private(set) var done = 0
    private(set) var total = 0
    /// Cómo acabó la última búsqueda.
    private(set) var summary: String?

    private static let batchSize = 50
    /// Open Library admite una petición por segundo a las apps que no dan un correo de contacto.
    private static let pause = Duration.milliseconds(1100)
    /// Apple admite unas 20 búsquedas por minuto.
    private static let applePause = Duration.seconds(3)

    func start(in context: ModelContext) {
        guard !isRunning else { return }
        isRunning = true
        summary = nil
        done = 0
        total = 0
        Task {
            do {
                let found = try await run(in: context)
                summary = Self.summary(found: found, total: total)
            } catch {
                try? context.save()
                summary = "La búsqueda de portadas se ha cortado. Repítela para seguir con las que faltan."
            }
            isRunning = false
        }
    }

    /// Revisa las portadas guardadas antes de que se comprobaran. Cada una se revisa una sola vez.
    func reviewOldCovers(in context: ModelContext) {
        guard let books = try? Self.booksToReview(in: context), books.contains(where: { $0.coverURL != nil }) else { return }
        start(in: context)
    }

    private static func summary(found: Int, total: Int) -> String {
        if total == 0 { return "Todas las portadas están revisadas." }
        if found == total { return "Portadas listas: \(found) de \(total)." }
        return "Portadas listas: \(found) de \(total). Para las demás no hay ninguna fiable."
    }

    private func run(in context: ModelContext) async throws -> Int {
        let books = try Self.booksToReview(in: context)
        let ids = books.map(\.id)
        total = ids.count

        // Las ediciones por ISBN, de muchas en muchas: traen páginas, ficha y la portada de esa edición por si no está en Apple Books.
        var editionCovers: [UUID: URL] = [:]
        let withISBN = books.compactMap { entry in entry.isbn.map { (id: entry.id, isbn: $0) } }
        for start in stride(from: 0, to: withISBN.count, by: Self.batchSize) {
            let batch = withISBN[start..<min(start + Self.batchSize, withISBN.count)]
            let editions = try await openLibrary.editions(isbns: batch.map(\.isbn))
            for (id, isbn) in batch {
                // El libro se vuelve a leer: ha podido borrarse mientras se esperaba la respuesta.
                guard let edition = editions[isbn], let entry = try Self.entry(id, in: context) else { continue }
                Self.fill(entry, pages: edition.pages, workID: edition.workID)
                editionCovers[id] = edition.coverURL
            }
            try context.save()
            try await Task.sleep(for: Self.pause)
        }

        var found = 0
        for id in ids {
            if let entry = try Self.entry(id, in: context), !entry.isCoverChecked {
                let (title, author, current) = (entry.title, entry.creator, entry.coverURL)
                let book = try await appleBook(title: title, author: author)
                var cover = book?.isSpanish == true ? book?.coverURL : nil
                if cover == nil {
                    // Mejor la portada de tu edición que la de una traducción.
                    cover = try await usable(editionCovers[id], title: title)
                }
                if cover == nil { cover = book?.coverURL }
                if cover == nil {
                    cover = try await openLibraryCover(id, title: title, author: author, current: current, in: context)
                }
                // Si mientras tanto has elegido tú una portada, se respeta.
                if let entry = try Self.entry(id, in: context), !entry.isCoverChecked {
                    entry.coverURL = cover
                    entry.isCoverChecked = cover != nil
                    if cover != nil { found += 1 }
                    try context.save()
                }
                try await Task.sleep(for: Self.applePause)
            }
            done += 1
        }
        return found
    }

    /// Si Apple rechaza la búsqueda, por ir muy seguidas o porque sí, se reintenta esperando cada vez más.
    private func appleBook(title: String, author: String) async throws -> AppleBooksClient.Book? {
        for wait in [5, 20, 60] {
            do {
                return try await apple.findBook(title: title, author: author)
            } catch CatalogError.badResponse(403), CatalogError.badResponse(429) {
                try await Task.sleep(for: .seconds(wait))
            }
        }
        return try await apple.findBook(title: title, author: author)
    }

    /// La que ya tenía el libro, si de verdad es una portada, o la de su ficha en Open Library.
    private func openLibraryCover(
        _ id: UUID, title: String, author: String, current: URL?, in context: ModelContext
    ) async throws -> URL? {
        if let cover = try await usable(current, title: title) { return cover }
        for result in try await openLibrary.findBooks(title: title, author: author) where result.coverURL != current {
            guard let cover = try await usable(result.coverURL, title: title) else { continue }
            if let entry = try Self.entry(id, in: context) { Self.fill(entry, pages: result.length, workID: result.externalID) }
            return cover
        }
        return nil
    }

    /// La misma dirección si lleva a una portada de verdad.
    private func usable(_ url: URL?, title: String) async throws -> URL? {
        guard let url else { return nil }
        do {
            return await CoverCheck.isCover(try await Catalog.get(URLRequest(url: url)), title: title) ? url : nil
        } catch CatalogError.badResponse(404) {
            return nil
        }
    }

    /// Completa solo lo que falta, sin pisar lo que ya tenga el libro.
    static func fill(_ entry: Entry, pages: Int?, workID: String?) {
        if entry.length == nil { entry.length = pages }
        if entry.externalID == nil, let workID {
            entry.externalSource = OpenLibraryClient.source
            entry.externalID = workID
        }
    }

    static func booksToReview(in context: ModelContext) throws -> [Entry] {
        let kind = MediaKind.book.rawValue
        return try context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.kindRaw == kind && !$0.isCoverChecked }))
    }

    private static func entry(_ id: UUID, in context: ModelContext) throws -> Entry? {
        try context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.id == id })).first
    }
}
