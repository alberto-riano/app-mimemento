import Foundation
import SwiftData
import Testing
@testable import MiMemento

@MainActor
struct GoodreadsImportTests {
    /// Filas con el formato de las exportaciones reales: ISBN como ="…", comillas dobladas, reseñas con HTML y saltos de línea.
    private static let csv = [
        "Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies",
        #"68428,"El imperio final (Nacidos de la bruma, #1)",Brandon  Sanderson,"Sanderson, Brandon",,"=""8466658890""","=""9788466658898""",5,4.49,Nova,Paperback,672,2016,2006,2023/12/27,2023/07/10,"favorites, fantasia","favorites (#1), fantasia (#2)",read,"Me encantó, ""de verdad"".<br/><br/>Repetiré &amp; seguiré.",,,2,0"#,
        #"2,Piranesi,Susanna Clarke,"Clarke, Susanna",,"=""""","=""""",0,4.22,,Kindle Edition,,2020,2020,,2025/07/14,to-read,to-read (#3),to-read,,,,0,0"#,
        #"3,Rayuela,Julio Cortázar,"Cortázar, Julio",,="",="9788420471891",0,4.2,,Paperback,736,,1963,,2025/08/01,currently-reading,currently-reading (#1),currently-reading,,,,1,0"#,
        #"4,Ulises,James Joyce,"Joyce, James",,,,2,3.7,,Paperback,900,1999,1922,,2024/01/01,dnf,dnf (#1),dnf,"Primera línea.\#nSegunda.",,Prestado,0,0"#,
    ].joined(separator: "\r\n")

    private func emptyContainer() throws -> ModelContainer {
        try ModelContainer(for: AppDatabase.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func readsTheExport() throws {
        let books = try GoodreadsImport(Data(("\u{FEFF}" + Self.csv).utf8)).books
        #expect(books.map(\.status) == [.finished, .pending, .inProgress, .abandoned])
        try #require(books.count == 4)
        #expect(books[0].title == "El imperio final")
        #expect(books[0].author == "Brandon Sanderson")
        #expect(books[0].isbn == "9788466658898")
        #expect(books[0].rating == 10)
        #expect(books[0].pages == 672)
        #expect(books[0].year == 2006)
        #expect(books[0].isFavorite)
        #expect(books[0].review == "Me encantó, \"de verdad\".\n\nRepetiré & seguiré.")
        let read = try #require(books[0].finishedAt)
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: read)
        #expect(day.year == 2023 && day.month == 12 && day.day == 27)
        #expect(books[1].isbn == nil)
        #expect(books[1].rating == nil)
        #expect(books[1].pages == nil)
        #expect(books[2].isbn == "9788420471891")
        #expect(books[3].review == "Primera línea.\nSegunda.\n\nNotas privadas: Prestado")
    }

    @Test func worksWithFewerColumnsAndWithoutReadDate() throws {
        let csv = "Title,Author,Exclusive Shelf\nNada,Carmen Laforet,read"
        let book = try #require(try GoodreadsImport(Data(csv.utf8)).books.first)
        #expect(book.title == "Nada")
        #expect(book.makeEntry().status == .finished)
        #expect(book.makeEntry().finishedAt == nil)
    }

    /// Al copiar la tabla de Numbers o Excel llegan tabuladores, el ISBN ya sin ="…" y las fechas en el formato del Mac.
    @Test func readsATableCopiedFromASpreadsheet() throws {
        let table = "\nTitle\tAuthor\tISBN13\tMy Rating\tDate Read\tExclusive Shelf\tMy Review\n"
            + "Nada\tCarmen Laforet\t9788423342792\t4\t27/12/2023\tread\t\"Corta, pero\nintensa.\"\n"
            + "Tomorrow, and Tomorrow\tGabrielle Zevin\t9,78E+12\t0\t\tto-read\t"
        let books = try GoodreadsImport(text: table).books
        try #require(books.count == 2)
        #expect(books[0].isbn == "9788423342792")
        #expect(books[0].rating == 8)
        #expect(books[0].review == "Corta, pero\nintensa.")
        #expect(books[0].finishedAt == GoodreadsImport.date("2023/12/27"))
        #expect(books[1].title == "Tomorrow, and Tomorrow")
        #expect(books[1].isbn == nil)
        #expect(books[1].status == .pending)
        #expect(GoodreadsImport.date("12/27/2023") == GoodreadsImport.date("2023/12/27"))
        #expect(GoodreadsImport.date("27/12/23") == GoodreadsImport.date("2023/12/27"))
    }

    @Test func recognizesTheExportedFile() throws {
        func response(_ path: String, _ headers: [String: String]) throws -> URLResponse {
            let url = try #require(URL(string: "https://www.goodreads.com" + path))
            return try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers))
        }
        #expect(GoodreadsPage.isExport(try response("/review_porter/export/1/goodreads_export.csv", ["Content-Type": "text/csv"])))
        #expect(GoodreadsPage.isExport(try response("/export", ["Content-Type": "text/plain", "Content-Disposition": "attachment; filename=x"])))
        #expect(!GoodreadsPage.isExport(try response("/review/import", ["Content-Type": "text/html; charset=utf-8"])))
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: GoodreadsImport.ImportError.self) { try GoodreadsImport(Data("fecha,importe\n1,2".utf8)) }
        #expect(throws: GoodreadsImport.ImportError.self) { try GoodreadsImport(Data()) }
    }

    @Test func importingTwiceDoesNotDuplicate() throws {
        let container = try emptyContainer()
        let context = container.mainContext
        // Añadido antes a mano, sin ISBN y con otra grafía.
        context.insert(Entry(kind: .book, title: "RAYUELA", creator: "Julio Cortazar"))
        let file = try GoodreadsImport(Data(Self.csv.utf8))
        #expect(try file.add(to: context) == 3)
        #expect(try file.add(to: context) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Entry>()) == 4)
    }

    @Test func backupKeepsGoodreadsData() throws {
        let entry = Entry(kind: .book, title: "Nada")
        entry.isbn = "9788423342792"
        entry.goodreadsID = "7"
        let backup = try Backup.decode(try Backup(entries: [entry]).encoded())
        let container = try emptyContainer()
        #expect(try backup.restore(into: container.mainContext) == 1)
        let restored = try #require(try container.mainContext.fetch(FetchDescriptor<Entry>()).first)
        #expect(restored.isbn == "9788423342792")
        #expect(restored.goodreadsID == "7")
    }

    @Test func parsesEditionsSkippingBrokenOnes() throws {
        let json = """
        {"ISBN:9788466658898":{"details":{"covers":[-1,123],"number_of_pages":672,"works":[{"key":"/works/OL1W"}]}},
         "ISBN:1":{"details":{"title":"Sin portada"}},
         "ISBN:2":{"details":{"covers":"mal"}}}
        """
        let editions = try OpenLibraryClient.parseEditions(Data(json.utf8))
        let expected = OpenLibraryClient.Edition(coverURL: OpenLibraryClient.coverURL(123), pages: 672, workID: "/works/OL1W")
        #expect(editions["9788466658898"] == expected)
        #expect(editions["1"] == OpenLibraryClient.Edition())
        #expect(editions["2"] == nil)
    }

    @Test func titleSearchRejectsOtherBooks() {
        #expect(OpenLibraryClient.isSameTitle("EL NOMBRE DE LA ROSA", "El nombre de la rosa"))
        #expect(OpenLibraryClient.isSameTitle("Sapiens: De animales a dioses", "Sapiens"))
        #expect(!OpenLibraryClient.isSameTitle("Juego de Tronos 4", "Juego de tronos"))
        #expect(!OpenLibraryClient.isSameTitle("Apostillas a El nombre de la rosa", "El nombre de la rosa"))
    }

    @Test func coverSearchOnlyFillsWhatIsMissing() {
        let entry = Entry(kind: .book, title: "Nada", length: 304)
        CoverFinder.fill(entry, coverURL: OpenLibraryClient.coverURL(5), pages: 200, workID: "/works/OL1W")
        #expect(entry.length == 304)
        #expect(entry.coverURL == OpenLibraryClient.coverURL(5))
        #expect(entry.externalID == "/works/OL1W")
    }
}
