import Foundation

enum Recommendations {
    enum Order: String, CaseIterable, Identifiable {
        case rating, recent

        var id: String { rawValue }

        var title: String {
            switch self {
            case .rating: "Mejor nota"
            case .recent: "Recientes"
            }
        }
    }

    /// Películas, series y directo que te han recomendado. Las que no tienen nota van al final.
    static func list(_ entries: [Entry], order: Order) -> [Entry] {
        let recommended = entries.filter { $0.recommendedBy != nil && LibrarySection.screen.kinds.contains($0.kind) }
        switch order {
        case .rating: return recommended.sorted { ($0.publicRating ?? -1, $0.addedAt) > ($1.publicRating ?? -1, $1.addedAt) }
        case .recent: return recommended.sorted { $0.addedAt > $1.addedAt }
        }
    }

    /// Pide a TMDB la nota de una obra que se añadió sin ella. Si falla, se queda sin nota.
    @MainActor
    static func loadPublicRating(_ entry: Entry) async {
        guard entry.publicRating == nil, entry.externalSource == TMDBClient.source, let id = entry.externalID else { return }
        let result = SearchResult(kind: entry.kind, source: TMDBClient.source, externalID: id, title: entry.title)
        guard let rating = try? await Catalog.details(result).publicRating, !entry.isDeleted else { return }
        entry.publicRating = rating
    }

    /// Búsqueda del título en Filmaffinity, que no ofrece sus notas a otras apps.
    static func filmaffinityURL(title: String) -> URL? {
        var components = URLComponents(string: "https://www.filmaffinity.com/es/search.php")
        components?.queryItems = [URLQueryItem(name: "stype", value: "title"), URLQueryItem(name: "stext", value: title)]
        return components?.url
    }
}
