import Foundation
import Testing
@testable import MiMemento

@MainActor
struct YearSummaryTests {
    private func finished(_ kind: MediaKind, _ title: String, rating: Int? = nil, year: Int = 2026, month: Int = 3, length: Int? = nil, creator: String = "", genres: [String] = []) -> Entry {
        let entry = Entry(kind: kind, title: title, creator: creator, genres: genres, length: length)
        entry.rating = rating
        entry.setStatus(.finished, on: Calendar.current.date(from: DateComponents(year: year, month: month, day: 10))!)
        return entry
    }

    @Test func separatesBooksFromScreen() {
        let entries = [
            finished(.book, "A", length: 300), finished(.movie, "B", length: 100), finished(.series, "C"),
            finished(.musical, "D"), finished(.book, "Otro año", year: 2025), Entry(kind: .movie, title: "Pendiente"),
        ]
        #expect(YearSummary(entries, year: 2026).countsText == "1 libro · 1 película · 1 serie · 1 en directo")
        #expect(YearSummary(entries, year: 2026, scope: .books).countsText == "1 libro")
        #expect(YearSummary(entries, year: 2026, scope: .screen).total == 3)
        #expect(YearSummary(entries, year: 2024).isEmpty)
    }

    @Test func bestPrefersRatingThenFavourites() {
        let favourite = finished(.movie, "Favorita", rating: 9, month: 1)
        favourite.isFavorite = true
        let entries = [finished(.movie, "Nueve", rating: 9, month: 6), finished(.movie, "Diez", rating: 10), favourite, finished(.movie, "Sin nota")]
        let summary = YearSummary(entries, year: 2026)
        #expect(summary.best(limit: 5).map(\.title) == ["Diez", "Favorita", "Nueve"])
        #expect(summary.highlights(limit: 6).map(\.title) == ["Diez", "Favorita", "Nueve", "Sin nota"])
        #expect(summary.highlights(limit: 2).count == 2)
    }

    @Test func findsCuriosities() throws {
        let entries = [
            finished(.book, "Corto", month: 5, length: 100, creator: "Ana"), finished(.book, "Largo", month: 5, length: 900, creator: "Ana"),
            finished(.movie, "X", month: 2, genres: ["Drama", "Comedia"]), finished(.series, "Y", month: 2, genres: ["Drama"]),
            finished(.movie, "Z", month: 9),
        ]
        let summary = YearSummary(entries, year: 2026)
        let busiest = try #require(summary.busiestMonth)
        #expect(Format.fullMonth(busiest.month) == "Febrero") // empata con mayo: gana el primero
        #expect(busiest.count == 2)
        #expect(summary.longestBook?.title == "Largo")
        #expect(summary.topAuthor?.name == "Ana")
        #expect(summary.topGenre?.name == "Drama")
        #expect(summary.months.map(\.entries.count) == [2, 2, 1])
    }

    @Test func undatedEntriesBelongToNoYear() {
        let entry = finished(.book, "Importado")
        entry.finishedAt = nil
        let summary = YearSummary([entry], year: Calendar.current.component(.year, from: .now))
        #expect(summary.isEmpty)
        #expect(summary.undatedCount == 1)
        #expect(LibraryStats.years([entry]).isEmpty)
        #expect(LibraryStats([entry], year: nil).finished.count == 1)
    }

    @Test func rendersImageWithoutCovers() async throws {
        let entries = (1...8).map { (number: Int) in finished(.book, "Libro \(number)", rating: number, length: 200) }
        let share = try #require(await YearShareCard.render(YearSummary(entries, year: 2026)))
        #expect(share.image.size == YearShareCard.size)
        #expect(share.image.scale == 3)
        #expect(share.title == "Mi 2026")
    }
}
