import Foundation

enum Format {
    static let locale = Locale(identifier: "es_ES")

    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
    }

    /// «12 ene»
    static func dayMonth(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    static func month(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).locale(locale))
    }

    /// «Enero»
    static func fullMonth(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).locale(locale)).capitalized(with: locale)
    }

    /// «12.345»
    static func count(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic).locale(locale))
    }

    /// «7,5» con una cifra decimal como mucho.
    static func score(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    /// Nombre corto de un mes, del 1 al 12: «Ene».
    static func monthName(_ month: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar.shortStandaloneMonthSymbols[month - 1].capitalized(with: locale)
    }

    /// «2 h 46 min»
    static func duration(minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}
