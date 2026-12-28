import Foundation
import SwiftData

/// Copia de seguridad en JSON de toda la biblioteca. Los datos solo viven en el iPhone, así que conviene exportarla de vez en cuando.
struct Backup: Codable {
    var version = 1
    var exportedAt = Date.now
    var entries: [Item]

    struct Item: Codable {
        var id: UUID
        var kind: String
        var status: String
        var title: String
        var originalTitle: String
        var year: Int?
        var creator: String
        var genres: [String]
        var synopsis: String
        var coverURL: URL?
        /// No está en las copias antiguas.
        var isCoverChecked: Bool?
        var externalSource: String?
        var externalID: String?
        var isbn: String?
        var goodreadsID: String?
        var length: Int?
        var seasons: Int?
        var rating: Int?
        var review: String
        var isFavorite: Bool
        var addedAt: Date
        var startedAt: Date?
        var finishedAt: Date?
        var progress: Int?
        var venue: String
        var city: String
        var recommendedBy: String?
        var publicRating: Double?
        var filmaffinityRating: Double?
    }

    init(entries: [Entry]) {
        self.entries = entries.map { entry in
            Item(
                id: entry.id, kind: entry.kindRaw, status: entry.statusRaw, title: entry.title,
                originalTitle: entry.originalTitle, year: entry.year, creator: entry.creator, genres: entry.genres,
                synopsis: entry.synopsis, coverURL: entry.coverURL, isCoverChecked: entry.isCoverChecked, externalSource: entry.externalSource,
                externalID: entry.externalID, isbn: entry.isbn, goodreadsID: entry.goodreadsID, length: entry.length, seasons: entry.seasons, rating: entry.rating,
                review: entry.review, isFavorite: entry.isFavorite, addedAt: entry.addedAt, startedAt: entry.startedAt,
                finishedAt: entry.finishedAt, progress: entry.progress, venue: entry.venue, city: entry.city,
                recommendedBy: entry.recommendedBy, publicRating: entry.publicRating, filmaffinityRating: entry.filmaffinityRating
            )
        }
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func decode(_ data: Data) throws -> Backup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Backup.self, from: data)
    }

    func encoded() throws -> Data { try Self.encoder().encode(self) }

    /// Añade lo que no esté ya en la biblioteca (por identificador) y devuelve cuántas obras ha añadido.
    @MainActor
    func restore(into context: ModelContext) throws -> Int {
        let existing = Set(try context.fetch(FetchDescriptor<Entry>()).map(\.id))
        var added = 0
        for item in entries where !existing.contains(item.id) {
            let entry = Entry(
                kind: MediaKind(rawValue: item.kind) ?? .movie, title: item.title, originalTitle: item.originalTitle,
                year: item.year, creator: item.creator, genres: item.genres, synopsis: item.synopsis,
                coverURL: item.coverURL, externalSource: item.externalSource, externalID: item.externalID,
                length: item.length, seasons: item.seasons
            )
            entry.id = item.id
            entry.kindRaw = item.kind
            entry.statusRaw = item.status
            entry.isCoverChecked = item.isCoverChecked ?? false
            entry.isbn = item.isbn
            entry.goodreadsID = item.goodreadsID
            entry.rating = item.rating
            entry.review = item.review
            entry.isFavorite = item.isFavorite
            entry.addedAt = item.addedAt
            entry.startedAt = item.startedAt
            entry.finishedAt = item.finishedAt
            entry.progress = item.progress
            entry.venue = item.venue
            entry.city = item.city
            entry.recommendedBy = item.recommendedBy
            entry.publicRating = item.publicRating
            entry.filmaffinityRating = item.filmaffinityRating
            context.insert(entry)
            added += 1
        }
        try context.save()
        return added
    }

    /// Nombre del archivo exportado: «MiMemento 2026-12-15.json».
    static var fileName: String {
        "MiMemento \(Date.now.formatted(.iso8601.year().month().day())).json"
    }
}
