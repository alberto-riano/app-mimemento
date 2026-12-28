import Foundation

/// El resumen de un año: lo terminado, lo mejor puntuado y algunas curiosidades. Usa la misma fecha que Estadísticas, para que las cifras coincidan.
struct YearSummary {
    enum Scope: String, CaseIterable, Identifiable {
        case all, books, screen

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: "Todo"
            case .books: LibrarySection.books.title
            case .screen: LibrarySection.screen.title
            }
        }

        var kinds: [MediaKind] {
            switch self {
            case .all: MediaKind.allCases
            case .books: LibrarySection.books.kinds
            case .screen: LibrarySection.screen.kinds
            }
        }
    }

    let year: Int
    let scope: Scope
    let stats: LibraryStats
    /// Terminadas sin fecha de fin: no se sabe de qué año son, así que no cuentan en ninguno.
    let undatedCount: Int
    private let calendar: Calendar

    init(_ entries: [Entry], year: Int, scope: Scope = .all, calendar: Calendar = .current) {
        self.year = year
        self.scope = scope
        self.calendar = calendar
        let entries = entries.filter { scope.kinds.contains($0.kind) }
        stats = LibraryStats(entries, year: year, calendar: calendar)
        undatedCount = entries.filter { $0.status == .finished && $0.finishedAt == nil }.count
    }

    var total: Int { stats.finished.count }
    var isEmpty: Bool { stats.finished.isEmpty }

    /// Las que se han puntuado, de mejor a peor. A igual nota, primero las favoritas y luego las más recientes.
    func best(_ kinds: [MediaKind] = MediaKind.allCases, limit: Int) -> [Entry] {
        stats.finished
            .filter { $0.rating != nil && kinds.contains($0.kind) }
            .sorted { ($0.rating ?? 0, $0.isFavorite ? 1 : 0, $0.sortDate) > ($1.rating ?? 0, $1.isFavorite ? 1 : 0, $1.sortDate) }
            .prefix(limit)
            .map { $0 }
    }

    /// Lo mejor de cada tipo, con el teatro y los musicales juntos.
    var bestByGroup: [(title: String, entries: [Entry])] {
        [("Los mejores libros", [MediaKind.book]), ("Las mejores películas", [.movie]), ("Las mejores series", [.series]), ("Lo mejor en directo", [.theater, .musical])]
            .map { ($0.0, best($0.1, limit: 5)) }
            .filter { !$0.1.isEmpty }
    }

    /// Para la imagen: las mejor puntuadas y, si no llegan, las más recientes sin puntuar.
    func highlights(limit: Int) -> [Entry] {
        let rated = best(limit: limit)
        let unrated = stats.finished.filter { $0.rating == nil }.sorted { $0.sortDate > $1.sortDate }
        return rated + unrated.prefix(limit - rated.count)
    }

    /// Lo terminado, agrupado por mes y en orden.
    var months: [(month: Date, entries: [Entry])] {
        Dictionary(grouping: stats.finished) { calendar.dateInterval(of: .month, for: $0.sortDate)?.start ?? $0.sortDate }
            .map { ($0.key, $0.value.sorted { $0.sortDate < $1.sortDate }) }
            .sorted { $0.0 < $1.0 }
    }

    /// El mes con más obras. A igualdad, el primero.
    var busiestMonth: (month: Date, count: Int)? {
        months.max { ($0.entries.count, $1.month) < ($1.entries.count, $0.month) }.map { ($0.month, $0.entries.count) }
    }

    var longestBook: Entry? {
        stats.finished.filter { $0.kind == .book && ($0.length ?? 0) > 0 }.max { ($0.length ?? 0) < ($1.length ?? 0) }
    }

    /// Autor con más de un libro este año.
    var topAuthor: (name: String, count: Int)? {
        Self.mostRepeated(stats.finished.filter { $0.kind == .book && !$0.creator.isEmpty }.map(\.creator))
    }

    /// Género que más se repite en pelis y series. Los de los libros llegan de Open Library, en inglés y poco fiables.
    var topGenre: (name: String, count: Int)? {
        Self.mostRepeated(stats.finished.filter { $0.kind == .movie || $0.kind == .series }.flatMap { Set($0.genres) })
    }

    /// «12 libros · 1 película · 3 series · 2 en directo»
    var countsText: String {
        func text(_ count: Int, _ one: String, _ many: String) -> String? {
            count == 0 ? nil : "\(count) \(count == 1 ? one : many)"
        }
        return [
            text(stats.count(.book), "libro", "libros"),
            text(stats.count(.movie), "película", "películas"),
            text(stats.count(.series), "serie", "series"),
            text(stats.count(.theater) + stats.count(.musical), "en directo", "en directo"),
        ].compactMap { $0 }.joined(separator: " · ")
    }

    /// Lo que más se repite, si se repite. A igualdad, por orden alfabético, para que no cambie cada vez.
    private static func mostRepeated(_ names: [String]) -> (name: String, count: Int)? {
        Dictionary(grouping: names, by: { $0 })
            .map { (name: $0.key, count: $0.value.count) }
            .filter { $0.count > 1 }
            .min { ($1.count, $0.name) < ($0.count, $1.name) }
    }
}
