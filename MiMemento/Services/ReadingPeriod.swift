import Foundation

/// De cuándo a cuándo se leyó o se vio una obra. Puede faltar uno de los extremos: Goodreads, por ejemplo, solo exporta el final.
struct ReadingPeriod: Equatable {
    let start: Date?
    let end: Date?
    /// Aún no se ha terminado: el periodo llega hasta hoy.
    let isOngoing: Bool

    init?(start: Date?, end: Date?, status: WatchStatus, calendar: Calendar = .current) {
        guard status != .pending else { return nil }
        let end = status == .finished ? end : nil
        // Un inicio posterior al final es un error de apunte: manda el final.
        let start = start.flatMap { start in
            end.map { calendar.startOfDay(for: start) <= calendar.startOfDay(for: $0) } ?? true ? start : nil
        }
        guard start != nil || end != nil else { return nil }
        self.start = start
        self.end = end
        isOngoing = status == .inProgress
    }

    /// Días contando el primero y el último, o `nil` si falta un extremo.
    func days(now: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let start, let last = end ?? (isOngoing ? now : nil) else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: last)).day
        return days.map { max($0, 0) + 1 }
    }

    /// «12 ene – 3 mar 2024», «Leído el 3 mar 2024» o «Desde el 12 ene 2024».
    func summary(for kind: MediaKind = .book, calendar: Calendar = .current) -> String {
        func finished(_ date: Date) -> String { "\(WatchStatus.finished.title(for: kind)) el \(Format.date(date))" }
        switch (start, end) {
        case let (start?, end?):
            if calendar.isDate(start, inSameDayAs: end) { return finished(end) }
            let sameYear = calendar.isDate(start, equalTo: end, toGranularity: .year)
            return "\(sameYear ? Format.dayMonth(start) : Format.date(start)) – \(Format.date(end))"
        case let (nil, end?): return finished(end)
        case let (start?, nil): return "\(isOngoing ? "Desde el" : "Empezado el") \(Format.date(start))"
        case (nil, nil): return ""
        }
    }

    /// Parte de un año que ocupa el periodo, de 0 (1 de enero) a 1 (31 de diciembre).
    struct YearSpan: Equatable, Identifiable {
        let year: Int
        let from: Double
        let to: Double
        var id: Int { year }
    }

    func yearSpans(now: Date = .now, calendar: Calendar = .current) -> [YearSpan] {
        guard let last = end ?? (isOngoing ? now : start) else { return [] }
        let first = calendar.startOfDay(for: min(start ?? last, last))
        guard let limit = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else { return [] }
        return (calendar.component(.year, from: first)...calendar.component(.year, from: last)).compactMap { year in
            guard let interval = calendar.date(from: DateComponents(year: year, month: 1, day: 1))
                .flatMap({ calendar.dateInterval(of: .year, for: $0) }) else { return nil }
            func fraction(_ date: Date) -> Double {
                min(max(date.timeIntervalSince(interval.start) / interval.duration, 0), 1)
            }
            return YearSpan(year: year, from: fraction(first), to: fraction(limit))
        }
    }
}

extension Entry {
    var readingPeriod: ReadingPeriod? { ReadingPeriod(start: startedAt, end: finishedAt, status: status) }
}
