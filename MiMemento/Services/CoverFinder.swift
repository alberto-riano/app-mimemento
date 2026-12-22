import Foundation
import Observation
import SwiftData

/// Busca en Open Library las portadas de los libros que no tienen, y de paso las páginas que falten.
/// Va guardando lo que encuentra: si se corta, al repetir sigue con los que queden sin portada.
@MainActor
@Observable
final class CoverFinder {
    static let shared = CoverFinder()

    private(set) var isRunning = false
    private(set) var done = 0
    private(set) var total = 0
    /// Cómo acabó la última búsqueda.
    private(set) var summary: String?

    private static let batchSize = 50
    /// Open Library admite una petición por segundo a las apps que no dan un correo de contacto.
    private static let pause = Duration.milliseconds(1100)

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

    private static func summary(found: Int, total: Int) -> String {
        if total == 0 { return "Todos los libros tienen ya portada." }
        if found == total { return "Portadas encontradas: \(found) de \(total)." }
        return "Portadas encontradas: \(found) de \(total). Las demás no están en Open Library."
    }

    private func run(in context: ModelContext) async throws -> Int {
        let client = OpenLibraryClient()
        let missing = try Self.booksWithoutCover(in: context)
        total = missing.count
        var found = 0

        // Primero por ISBN, de muchos en muchos: da la portada de la edición exacta.
        var pending = missing.filter { $0.isbn == nil }.map(\.id)
        let withISBN = missing.compactMap { entry in entry.isbn.map { (id: entry.id, isbn: $0) } }
        for start in stride(from: 0, to: withISBN.count, by: Self.batchSize) {
            let batch = withISBN[start..<min(start + Self.batchSize, withISBN.count)]
            let editions = try await client.editions(isbns: batch.map(\.isbn))
            for (id, isbn) in batch {
                // El libro se vuelve a leer: ha podido borrarse mientras se esperaba la respuesta.
                guard let entry = try Self.entry(id, in: context) else { done += 1; continue }
                if let edition = editions[isbn] {
                    Self.fill(entry, coverURL: edition.coverURL, pages: edition.pages, workID: edition.workID)
                }
                if entry.coverURL == nil {
                    pending.append(id)
                } else {
                    found += 1
                    done += 1
                }
            }
            try context.save()
            try await Task.sleep(for: Self.pause)
        }

        // El resto, uno a uno por título y autor.
        for id in pending {
            if let entry = try Self.entry(id, in: context), entry.coverURL == nil {
                let result = try await client.findBook(title: entry.title, author: entry.creator)
                if let result, let entry = try Self.entry(id, in: context) {
                    Self.fill(entry, coverURL: result.coverURL, pages: result.length, workID: result.externalID)
                    if entry.coverURL != nil { found += 1 }
                    try context.save()
                }
                try await Task.sleep(for: Self.pause)
            }
            done += 1
        }
        return found
    }

    /// Completa solo lo que falta, sin pisar lo que ya tenga el libro.
    static func fill(_ entry: Entry, coverURL: URL?, pages: Int?, workID: String?) {
        if entry.coverURL == nil { entry.coverURL = coverURL }
        if entry.length == nil { entry.length = pages }
        if entry.externalID == nil, let workID {
            entry.externalSource = OpenLibraryClient.source
            entry.externalID = workID
        }
    }

    static func booksWithoutCover(in context: ModelContext) throws -> [Entry] {
        let kind = MediaKind.book.rawValue
        return try context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.kindRaw == kind }))
            .filter { $0.coverURL == nil }
    }

    private static func entry(_ id: UUID, in context: ModelContext) throws -> Entry? {
        try context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.id == id })).first
    }
}
