import Foundation

/// Filtra la biblioteca por cuándo se terminó cada obra. Cuenta la fecha de fin, no la de añadido.
enum DateFilter: Hashable {
    case all
    case year(Int)
    case month(year: Int, month: Int)
    /// Terminadas sin fecha, como algunos libros importados de Goodreads.
    case undated

    var year: Int? {
        switch self {
        case .year(let year), .month(let year, _): year
        case .all, .undated: nil
        }
    }

    var title: String {
        switch self {
        case .all: "Siempre"
        case .year(let year): String(year)
        case .month(let year, let month): "\(Format.monthName(month).lowercased()) \(year)"
        case .undated: "Sin fecha"
        }
    }

    func includes(_ entry: Entry, calendar: Calendar = .current) -> Bool {
        if self == .all { return true }
        guard entry.status == .finished else { return false }
        guard let date = entry.finishedAt else { return self == .undated }
        switch self {
        case .all: return true
        case .year(let year): return calendar.component(.year, from: date) == year
        case .month(let year, let month):
            return calendar.component(.year, from: date) == year && calendar.component(.month, from: date) == month
        case .undated: return false
        }
    }

    /// Años con algo terminado, del más reciente al más antiguo.
    static func years(_ entries: [Entry], calendar: Calendar = .current) -> [Int] {
        Set(finishedDates(entries).map { calendar.component(.year, from: $0) }).sorted(by: >)
    }

    /// Meses de un año con algo terminado, y cuánto.
    static func months(_ entries: [Entry], year: Int, calendar: Calendar = .current) -> [(month: Int, count: Int)] {
        let months = finishedDates(entries)
            .filter { calendar.component(.year, from: $0) == year }
            .map { calendar.component(.month, from: $0) }
        return Dictionary(grouping: months) { $0 }.map { ($0.key, $0.value.count) }.sorted { $0.month < $1.month }
    }

    private static func finishedDates(_ entries: [Entry]) -> [Date] {
        entries.filter { $0.status == .finished }.compactMap(\.finishedAt)
    }
}
