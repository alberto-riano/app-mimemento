import Foundation
import SwiftData

enum LibraryService {
    /// La obra de la biblioteca que viene de esa ficha del catálogo, si ya se añadió.
    @MainActor
    static func existing(_ result: SearchResult, in context: ModelContext) -> Entry? {
        let source: String? = result.source
        let externalID: String? = result.externalID
        let descriptor = FetchDescriptor<Entry>(predicate: #Predicate {
            $0.externalSource == source && $0.externalID == externalID
        })
        return try? context.fetch(descriptor).first
    }

    /// Busca en título, título original, autor, sala y géneros sin distinguir mayúsculas ni tildes.
    static func matches(_ entry: Entry, query: String) -> Bool {
        let query = normalize(query)
        guard !query.isEmpty else { return true }
        let text = [entry.title, entry.originalTitle, entry.creator, entry.venue, entry.city, entry.genres.joined(separator: " ")]
            .joined(separator: " ")
        return normalize(text).contains(query)
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Format.locale)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
