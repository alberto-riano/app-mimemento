import Foundation
import SwiftData
import Testing
@testable import MiMemento

struct TMDBParsingTests {
    @Test func parsesMovieSearch() throws {
        let json = """
        {"page":1,"results":[
          {"id":693134,"title":"Dune: Parte dos","original_title":"Dune: Part Two","release_date":"2024-02-27","overview":"Paul Atreides se une a los Fremen.","poster_path":"/abc.jpg"},
          {"id":1,"title":"","release_date":""}
        ]}
        """
        let results = try TMDBClient.parseSearch(Data(json.utf8), kind: .movie)
        #expect(results.count == 1)
        let dune = try #require(results.first)
        #expect(dune.externalID == "693134")
        #expect(dune.year == 2024)
        #expect(dune.originalTitle == "Dune: Part Two")
        #expect(dune.coverURL?.absoluteString == "https://image.tmdb.org/t/p/w500/abc.jpg")
    }

    @Test func parsesSeriesSearchAndDetails() throws {
        let search = """
        {"results":[{"id":95396,"name":"Separación","original_name":"Severance","first_air_date":"2022-02-17","overview":"","poster_path":null}]}
        """
        let result = try #require(try TMDBClient.parseSearch(Data(search.utf8), kind: .series).first)
        #expect(result.title == "Separación")
        #expect(result.coverURL == nil)

        let details = """
        {"overview":"Mark lidera un equipo.","number_of_seasons":2,"episode_run_time":[50],
         "genres":[{"id":18,"name":"Drama"}],"created_by":[{"name":"Dan Erickson"}],"credits":{"crew":[]},"poster_path":"/s.jpg"}
        """
        let full = try TMDBClient.parseDetails(Data(details.utf8), into: result)
        #expect(full.creator == "Dan Erickson")
        #expect(full.seasons == 2)
        #expect(full.genres == ["Drama"])
        #expect(full.synopsis == "Mark lidera un equipo.")
        #expect(full.coverURL != nil)
    }

    @Test func movieDetailsTakeDirectorsAndRuntime() throws {
        let base = SearchResult(kind: .movie, source: TMDBClient.source, externalID: "1", title: "X")
        let details = """
        {"runtime":166,"genres":[],"credits":{"crew":[{"name":"Denis Villeneuve","job":"Director"},{"name":"Hans Zimmer","job":"Original Music Composer"}]}}
        """
        let full = try TMDBClient.parseDetails(Data(details.utf8), into: base)
        #expect(full.creator == "Denis Villeneuve")
        #expect(full.length == 166)
    }
}

struct OpenLibraryParsingTests {
    @Test func parsesSearch() throws {
        let json = """
        {"numFound":1,"docs":[{"key":"/works/OL1W","title":"El infinito en un junco","author_name":["Irene Vallejo"],
          "first_publish_year":2019,"cover_i":12345,"number_of_pages_median":452,"subject":["Libros","Historia","Ensayo","Grecia"]}]}
        """
        let book = try #require(try OpenLibraryClient.parseSearch(Data(json.utf8)).first)
        #expect(book.externalID == "/works/OL1W")
        #expect(book.creator == "Irene Vallejo")
        #expect(book.length == 452)
        #expect(book.genres.count == 3)
        #expect(book.coverURL?.absoluteString == "https://covers.openlibrary.org/b/id/12345-L.jpg")
    }

    @Test(arguments: [
        #"{"description":"Un ensayo.\n----------\nFuente: x"}"#,
        #"{"description":{"type":"/type/text","value":"Un ensayo."}}"#,
    ])
    func parsesWorkDescription(json: String) throws {
        let base = SearchResult(kind: .book, source: OpenLibraryClient.source, externalID: "/works/OL1W", title: "X")
        #expect(try OpenLibraryClient.parseWork(Data(json.utf8), into: base).synopsis == "Un ensayo.")
    }
}

struct EntryTests {
    @Test func finishingSetsDates() {
        let book = Entry(kind: .book, title: "Libro")
        book.setStatus(.inProgress, on: Date(timeIntervalSince1970: 0))
        book.setStatus(.finished, on: Date(timeIntervalSince1970: 100))
        #expect(book.startedAt == Date(timeIntervalSince1970: 0))
        #expect(book.finishedAt == Date(timeIntervalSince1970: 100))
    }

    @Test func startingAgainClearsTheEnd() {
        let book = Entry(kind: .book, title: "Libro")
        book.setStatus(.finished, on: Date(timeIntervalSince1970: 100))
        book.setStatus(.inProgress, on: Date(timeIntervalSince1970: 200))
        #expect(book.finishedAt == nil)
        book.setStatus(.finished, on: Date(timeIntervalSince1970: 300))
        #expect(book.finishedAt == Date(timeIntervalSince1970: 300))
    }

    @Test func liveShowsOnlyHavePendingAndSeen() {
        #expect(MediaKind.theater.statuses == [.pending, .finished])
        #expect(WatchStatus.pending.title(for: .musical) == "Quiero ir")
        #expect(WatchStatus.finished.title(for: .book) == "Leído")
    }

    @Test func searchIgnoresAccentsAndCase() {
        let entry = Entry(kind: .book, title: "El infinito en un junco", creator: "Irene Vallejo")
        #expect(LibraryService.matches(entry, query: "VALLEJO"))
        #expect(LibraryService.matches(entry, query: "ínfinito"))
        #expect(!LibraryService.matches(entry, query: "dune"))
    }
}

struct StatsTests {
    private func finished(_ kind: MediaKind, rating: Int?, year: Int, length: Int? = nil) -> Entry {
        let entry = Entry(kind: kind, title: "x", length: length)
        entry.rating = rating
        entry.setStatus(.finished, on: Calendar.current.date(from: DateComponents(year: year, month: 3, day: 1))!)
        return entry
    }

    @Test func countsOnlyTheChosenYear() {
        let entries = [
            finished(.movie, rating: 8, year: 2026, length: 120),
            finished(.movie, rating: 6, year: 2026, length: 90),
            finished(.book, rating: nil, year: 2025, length: 300),
            Entry(kind: .series, title: "pendiente"),
        ]
        let stats = LibraryStats(entries, year: 2026)
        #expect(stats.count(.movie) == 2)
        #expect(stats.count(.book) == 0)
        #expect(stats.averageRating() == 7)
        #expect(stats.movieMinutes == 210)
        #expect(stats.monthly().count == 12 * MediaKind.allCases.count)
        #expect(LibraryStats(entries, year: nil).pagesRead == 300)
        #expect(LibraryStats.years(entries) == [2026, 2025])
    }
}

@MainActor
struct BackupTests {
    @Test func roundTripsWithoutDuplicates() throws {
        let container = try ModelContainer(for: AppDatabase.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let show = Entry(kind: .musical, title: "El Rey León", status: .finished)
        show.venue = "Teatro Lope de Vega"
        show.rating = 9
        context.insert(show)
        try context.save()

        let data = try Backup(entries: [show]).encoded()
        let backup = try Backup.decode(data)
        #expect(try backup.restore(into: context) == 0)

        let other = try ModelContainer(for: AppDatabase.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        #expect(try backup.restore(into: other.mainContext) == 1)
        let restored = try #require(try other.mainContext.fetch(FetchDescriptor<Entry>()).first)
        #expect(restored.id == show.id)
        #expect(restored.kind == .musical)
        #expect(restored.venue == "Teatro Lope de Vega")
        #expect(restored.rating == 9)
    }
}

struct BookshelfTests {
    private func book(_ title: String = "Nada", pages: Int?) -> SpineBook {
        SpineBook(id: UUID(), title: title, author: "", length: pages, coverURL: nil, rating: nil)
    }

    @Test func thicknessGrowsWithPagesWithinLimits() {
        #expect(book(pages: 10).thickness == 30)
        #expect(book(pages: 300).thickness < book(pages: 700).thickness)
        #expect(book(pages: 5000).thickness == 64)
        #expect(book(pages: nil).thickness == book(pages: 0).thickness)
    }

    @Test func casesShareHeightAndGrowWithLength() {
        func box(_ kind: MediaKind, title: String = "x", length: Int? = nil, seasons: Int? = nil) -> SpineBook {
            SpineBook(id: UUID(), title: title, author: "", length: length, coverURL: nil, rating: nil, kind: kind, seasons: seasons)
        }
        #expect(box(.movie, title: "Dune").height == box(.series, title: "Separación").height)
        #expect(box(.movie, length: 90).thickness < box(.movie, length: 180).thickness)
        #expect(box(.series, seasons: 1).thickness < box(.series, seasons: 6).thickness)
        #expect(box(.series, seasons: 30).thickness == 64)
    }

    @Test func sameTitleAlwaysLooksTheSame() {
        #expect(book("Rayuela", pages: 1).height == book("Rayuela", pages: 2).height)
        #expect(book("Rayuela", pages: 1).fallbackColor == book("Rayuela", pages: 2).fallbackColor)
    }

    @Test func rowsKeepOrderAndFitWidth() {
        let books = (0..<20).map { book("Libro \($0)", pages: $0 * 60) }
        let rows = ShelfRow.rows(books, width: 340)
        #expect(rows.flatMap(\.books) == books)
        for row in rows {
            let width = row.books.map(\.thickness).reduce(0, +) + ShelfRow.spacing * CGFloat(row.books.count - 1)
            #expect(width <= 340)
        }
        #expect(ShelfRow.rows([], width: 340).isEmpty)
        #expect(ShelfRow.rows(books, width: 0).count == books.count)
    }

    @Test func shelfOrderGoesAroundTheRainbowAndEndsInGrays() {
        // Rojo, granate rosado, teja, ocre, amarillo, verde, azul, blanco, gris y negro.
        let colors: [UInt32] = [0xE02020, 0x802028, 0xA5502F, 0xB9873A, 0xE0D020, 0x20A040, 0x2040C0, 0xF5F5F5, 0x808080, 0x101010]
        #expect(colors.shuffled().sorted { SpineColor(hex: $0).shelfOrder < SpineColor(hex: $1).shelfOrder } == colors)
    }

    @Test func dominantColorPrefersVividOverWhite() throws {
        let white = Array(repeating: [UInt8](arrayLiteral: 255, 255, 255, 255), count: 60).flatMap { $0 }
        let red = Array(repeating: [UInt8](arrayLiteral: 200, 20, 20, 255), count: 40).flatMap { $0 }
        let color = try #require(SpineColor.dominant(rgba: white + red))
        #expect(color.red > 0.7 && color.green < 0.1)
        #expect(!color.prefersDarkText)
        #expect(SpineColor.dominant(rgba: []) == nil)
    }
}

struct ReadingPeriodTests {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    @Test func countsFirstAndLastDay() throws {
        let period = try #require(ReadingPeriod(start: date(2024, 1, 12), end: date(2024, 3, 3), status: .finished))
        #expect(period.days() == 52)
        #expect(period.summary() == "\(Format.dayMonth(date(2024, 1, 12))) – \(Format.date(date(2024, 3, 3)))")
    }

    @Test func worksWithOnlyTheEnd() throws {
        let period = try #require(ReadingPeriod(start: nil, end: date(2024, 3, 3), status: .finished))
        #expect(period.days() == nil)
        #expect(period.summary().hasPrefix("Leído el"))
        #expect(period.summary(for: .movie).hasPrefix("Visto el"))
        #expect(period.yearSpans().count == 1)
    }

    @Test func ignoresStartAfterEnd() throws {
        let period = try #require(ReadingPeriod(start: date(2024, 5, 1), end: date(2024, 3, 3), status: .finished))
        #expect(period.start == nil)
    }

    @Test func ongoingRunsUntilToday() throws {
        let period = try #require(ReadingPeriod(start: date(2024, 3, 1), end: nil, status: .inProgress))
        #expect(period.days(now: date(2024, 3, 10)) == 10)
        #expect(ReadingPeriod(start: date(2024, 3, 1), end: nil, status: .pending) == nil)
        #expect(ReadingPeriod(start: nil, end: nil, status: .finished) == nil)
    }

    @Test func splitsAcrossYears() throws {
        let period = try #require(ReadingPeriod(start: date(2023, 12, 1), end: date(2024, 1, 31), status: .finished))
        let spans = period.yearSpans()
        #expect(spans.map(\.year) == [2023, 2024])
        #expect(spans[0].from > 0.9 && spans[0].to == 1)
        #expect(spans[1].from == 0 && spans[1].to < 0.1)
    }
}

struct SpineSwipeTests {
    @Test func liftFadesAwayFromTheFinger() {
        let finger = CGPoint(x: 100, y: 50)
        let under = SpineSwipe.lift(frame: CGRect(x: 90, y: 0, width: 40, height: 150), finger: finger)
        let next = SpineSwipe.lift(frame: CGRect(x: 131, y: 0, width: 40, height: 150), finger: finger)
        #expect(under == SpineSwipe.maxLift)
        #expect(next > 0 && next < under)
        #expect(SpineSwipe.tapIntensity(thickness: 30) < SpineSwipe.tapIntensity(thickness: 60))
        #expect(SpineSwipe.tapIntensity(thickness: 200) == 1)
        #expect(SpineSwipe.lift(frame: CGRect(x: 300, y: 0, width: 40, height: 150), finger: finger) == 0)
        #expect(SpineSwipe.lift(frame: CGRect(x: 90, y: 200, width: 40, height: 150), finger: finger) == 0)
    }
}

@MainActor
struct FinishCelebrationTests {
    @Test func returnsToAShelfWithTheLatestOfItsSection() {
        func entry(_ kind: MediaKind, _ status: WatchStatus = .finished, day: Double) -> Entry {
            let entry = Entry(kind: kind, title: "\(kind) \(day)", status: status)
            entry.finishedAt = Date(timeIntervalSince1970: day * 86_400)
            return entry
        }
        let done = entry(.movie, day: 9)
        let old = entry(.series, day: 1), recent = entry(.musical, day: 5)
        let all = [old, done, entry(.book, day: 6), entry(.movie, .pending, day: 7), recent]
        #expect(FinishCelebration.neighbours(of: done, in: all).map(\.id) == [recent.id, old.id])
        #expect(FinishCelebration.neighbours(of: done, in: all, limit: 1).map(\.id) == [recent.id])
    }
}

struct LibrarySectionTests {
    @Test func everyKindIsInExactlyOneSection() {
        let kinds = LibrarySection.allCases.flatMap(\.kinds)
        #expect(kinds.count == MediaKind.allCases.count)
        #expect(Set(kinds) == Set(MediaKind.allCases))
    }
}

@MainActor
struct RecommendationTests {
    private func movie(_ title: String, by name: String?, tmdb: Double? = nil) -> Entry {
        let entry = Entry(kind: .movie, title: title)
        entry.recommendedBy = name
        entry.publicRating = tmdb
        return entry
    }

    @Test func listsOnlyRecommendedByRating() {
        let entries = [
            movie("Sin nota", by: ""), movie("Mía", by: nil, tmdb: 10),
            movie("TMDB", by: "Ana", tmdb: 7), movie("Mejor", by: "Luis", tmdb: 8.1),
        ]
        #expect(Recommendations.list(entries, order: .rating).map(\.title) == ["Mejor", "TMDB", "Sin nota"])
    }

    @Test func tmdbRatingNeedsVotes() throws {
        let json = """
        {"results":[{"id":1,"title":"A","vote_average":8.1,"vote_count":900},{"id":2,"title":"B","vote_average":0,"vote_count":0}]}
        """
        #expect(try TMDBClient.parseSearch(Data(json.utf8), kind: .movie).map(\.publicRating) == [8.1, nil])
    }

    @Test func backupKeepsRecommendation() throws {
        let data = try Backup(entries: [movie("Dune", by: "Ana", tmdb: 8.1)]).encoded()
        let item = try #require(try Backup.decode(data).entries.first)
        #expect(item.recommendedBy == "Ana")
        #expect(item.publicRating == 8.1)
    }

    @Test func filmaffinitySearchEscapesTheTitle() {
        #expect(Recommendations.filmaffinityURL(title: "El niño & yo")?.absoluteString
            == "https://www.filmaffinity.com/es/search.php?stype=title&stext=El%20ni%C3%B1o%20%26%20yo")
    }
}

struct WatchOptionsTests {
    @Test func readsSpainWithoutRepeating() throws {
        let json = """
        {"id":1,"results":{"US":{"flatrate":[{"provider_id":9,"provider_name":"Hulu","logo_path":"/h.jpg"}]},
          "ES":{"link":"https://www.themoviedb.org/movie/1/watch?locale=ES",
            "flatrate":[{"provider_id":8,"provider_name":"Netflix","logo_path":"/n.jpg"},{"provider_id":1796,"provider_name":"Netflix Standard with Ads","logo_path":"/a.jpg"},
                        {"provider_id":1899,"provider_name":"HBO Max","logo_path":"/m.jpg"},{"provider_id":2472,"provider_name":"HBO Max Amazon Channel","logo_path":"/c.jpg"}],
            "ads":[{"provider_id":8,"provider_name":"Netflix","logo_path":"/n.jpg"}],
            "rent":[{"provider_id":2,"provider_name":"Apple TV","logo_path":null}],"buy":[{"provider_id":2,"provider_name":"Apple TV","logo_path":null}]}}}
        """
        let options = try #require(try WatchOptions.parse(Data(json.utf8)))
        #expect(options.included.map(\.name) == ["Netflix", "HBO Max"])
        #expect(options.included.first?.logoURL?.absoluteString == "https://image.tmdb.org/t/p/w92/n.jpg")
        #expect(options.paid.map(\.name) == ["Apple TV"])
    }

    @Test func isNilWhenNotInSpain() throws {
        #expect(try WatchOptions.parse(Data(#"{"results":{"US":{}}}"#.utf8)) == nil)
        #expect(try WatchOptions.parse(Data(#"{"results":{"ES":{"link":"x"}}}"#.utf8)) == nil)
    }
}

struct DateFilterTests {
    private func finished(_ year: Int?, _ month: Int = 1) -> Entry {
        let entry = Entry(kind: .book, title: "x", status: .finished)
        entry.finishedAt = year.map { Calendar.current.date(from: DateComponents(year: $0, month: month, day: 15))! }
        return entry
    }

    @Test func filtersByYearMonthAndUndated() {
        let entries = [finished(2026, 3), finished(2026, 3), finished(2026, 5), finished(2025, 3), finished(nil), Entry(kind: .book, title: "pendiente")]
        func count(_ filter: DateFilter) -> Int { entries.filter { filter.includes($0) }.count }
        #expect(count(.all) == 6)
        #expect(count(.year(2026)) == 3)
        #expect(count(.month(year: 2026, month: 3)) == 2)
        #expect(count(.undated) == 1)
        #expect(DateFilter.years(entries) == [2026, 2025])
        #expect(DateFilter.months(entries, year: 2026).map(\.month) == [3, 5])
        #expect(DateFilter.months(entries, year: 2026).map(\.count) == [2, 1])
    }
}

struct RatingTests {
    @Test func ratingMarksAsFinished() {
        let movie = Entry(kind: .movie, title: "Dune")
        movie.rate(8, on: Date(timeIntervalSince1970: 100))
        #expect(movie.status == .finished)
        #expect(movie.finishedAt == Date(timeIntervalSince1970: 100))
        movie.rate(nil)
        #expect(movie.rating == nil)
        #expect(movie.status == .finished)
    }

    @Test func ratingKeepsAbandonedAndOldDates() {
        let book = Entry(kind: .book, title: "x", status: .abandoned)
        book.rate(3)
        #expect(book.status == .abandoned)
        let read = Entry(kind: .book, title: "y")
        read.setStatus(.finished, on: Date(timeIntervalSince1970: 100))
        read.rate(9)
        #expect(read.finishedAt == Date(timeIntervalSince1970: 100))
    }
}
