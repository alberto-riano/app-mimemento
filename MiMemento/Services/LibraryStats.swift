import Foundation

/// Cifras de Estadísticas, en Perfil. Con `year` solo cuenta lo terminado ese año; lo que no tiene fecha de fin (Goodreads no siempre la trae) solo cuenta en «Siempre».
struct LibraryStats {
    let finished: [Entry]
    let year: Int?

    init(_ entries: [Entry], year: Int?, calendar: Calendar = .current) {
        self.year = year
        finished = entries.filter { entry in
            guard entry.status == .finished else { return false }
            guard let year else { return true }
            return entry.finishedAt.map { calendar.component(.year, from: $0) } == year
        }
    }

    func count(_ kind: MediaKind) -> Int { finished.filter { $0.kind == kind }.count }

    var countsByKind: [(kind: MediaKind, count: Int)] {
        MediaKind.allCases.map { ($0, count($0)) }.filter { $0.count > 0 }
    }

    func averageRating(_ kind: MediaKind? = nil) -> Double? {
        let ratings = finished.filter { kind == nil || $0.kind == kind }.compactMap(\.rating)
        guard !ratings.isEmpty else { return nil }
        return Double(ratings.reduce(0, +)) / Double(ratings.count)
    }

    /// Cuántas obras tienen cada nota, del 1 al 10.
    var ratingDistribution: [(score: Int, count: Int)] {
        let ratings = finished.compactMap(\.rating)
        return (1...10).map { score in (score, ratings.filter { $0 == score }.count) }
    }

    /// Terminadas por mes del año elegido, con todos los meses aunque estén a cero.
    func monthly(calendar: Calendar = .current) -> [(month: Date, kind: MediaKind, count: Int)] {
        guard let year else { return [] }
        var result: [(Date, MediaKind, Int)] = []
        for month in 1...12 {
            let start = calendar.date(from: DateComponents(year: year, month: month, day: 1))!
            let inMonth = finished.filter { calendar.component(.month, from: $0.sortDate) == month }
            for kind in MediaKind.allCases {
                result.append((start, kind, inMonth.filter { $0.kind == kind }.count))
            }
        }
        return result
    }

    /// Minutos de películas vistas.
    var movieMinutes: Int { finished.filter { $0.kind == .movie }.compactMap(\.length).reduce(0, +) }

    var pagesRead: Int { finished.filter { $0.kind == .book }.compactMap(\.length).reduce(0, +) }

    var topRated: [Entry] {
        finished.filter { $0.rating != nil }
            .sorted { ($0.rating ?? 0, $0.sortDate) > ($1.rating ?? 0, $1.sortDate) }
            .prefix(5)
            .map { $0 }
    }

    /// Años con algo terminado, del más reciente al más antiguo.
    static func years(_ entries: [Entry], calendar: Calendar = .current) -> [Int] {
        Set(entries.filter { $0.status == .finished }.compactMap(\.finishedAt).map { calendar.component(.year, from: $0) }).sorted(by: >)
    }
}
