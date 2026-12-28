import Foundation
import Testing
@testable import MiMemento

@MainActor
struct CoverTests {
    @Test func parsesAppleBooksWithBigCovers() throws {
        let json = """
        {"resultCount":2,"results":[
         {"trackName":"Invisible","artistName":"Eloy Moreno","artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/a/b.jpg/100x100bb.jpg"},
         {"trackName":"Sin imagen","artistName":"Nadie"}]}
        """
        let books = try AppleBooksClient.parse(Data(json.utf8))
        try #require(books.count == 1)
        #expect(books[0].coverURL.absoluteString == "https://is1-ssl.mzstatic.com/image/thumb/a/b.jpg/600x900bb.jpg")
    }

    @Test func prefersTheSpanishEditionWithTheExactTitle() throws {
        func book(_ title: String, _ synopsis: String, _ file: String) throws -> AppleBooksClient.Book {
            let url = try #require(URL(string: "https://example.com/\(file)"))
            return .init(title: title, author: "Fernando Aramburu", coverURL: url, isSpanish: AppleBooksClient.isSpanish(synopsis))
        }
        let books = [
            try book("Patria", "Dieser epochale Roman über Schuld und Vergebung, Freundschaft und Liebe.", "aleman"),
            try book("Patria (novela gráfica)", "Una adaptación de la novela más conmovedora de los últimos años.", "comic"),
            try book("Patria", "<b>Una novela conmovedora, difícil de olvidar, sobre los últimos treinta años.</b>", "novela"),
        ]
        #expect(AppleBooksClient.best(books, title: "Patria", author: "Fernando Aramburu")?.coverURL.lastPathComponent == "novela")
        #expect(AppleBooksClient.best(Array(books.prefix(2)), title: "Patria", author: "Fernando Aramburu")?.coverURL.lastPathComponent == "comic")
        #expect(AppleBooksClient.best(books, title: "Patria", author: "Otra Persona") == nil)
    }

    @Test func titlesMatchOnlyTheSameBook() {
        #expect(BookMatch.isSameTitle("EL NOMBRE DE LA ROSA", "El nombre de la rosa"))
        #expect(BookMatch.isSameTitle("Sapiens: De animales a dioses", "Sapiens"))
        #expect(BookMatch.isSameTitle("Sapiens. De animales a dioses", "Sapiens"))
        #expect(!BookMatch.isSameTitle("Dr. Jekyll y Mr. Hyde", "Dr. No"))
        #expect(BookMatch.isSameTitle("El imperio final (Nacidos de la bruma [Mistborn] 1)", "El imperio final"))
        #expect(!BookMatch.isSameTitle("Juego de Tronos 4", "Juego de tronos"))
        #expect(!BookMatch.isSameTitle("Apostillas a El nombre de la rosa", "El nombre de la rosa"))
        #expect(!BookMatch.isSameTitle("", ""))
    }

    @Test func authorsMatchDespiteInitialsAndCoauthors() {
        #expect(BookMatch.isSameAuthor("J.R.R. Tolkien", "J. R. R. Tolkien"))
        #expect(BookMatch.isSameAuthor("Gabriel García Márquez", "Gabriel Garcia Marquez"))
        #expect(BookMatch.isSameAuthor("Terry Pratchett & Neil Gaiman", "Neil Gaiman"))
        #expect(!BookMatch.isSameAuthor("Paul Auster", "Eloy Moreno"))
        #expect(!BookMatch.isSameAuthor("Paul Auster", "Paul Smith"))
        #expect(!BookMatch.isSameAuthor("", "Eloy Moreno"))
    }

    @Test func screenshotsAreNotCovers() {
        #expect(CoverCheck.hasCoverShape(width: 333, height: 500))
        #expect(!CoverCheck.hasCoverShape(width: 1170, height: 2532))
        #expect(!CoverCheck.hasCoverShape(width: 1280, height: 720))
        #expect(!CoverCheck.hasCoverShape(width: 1, height: 1))
        #expect(CoverCheck.looksLikeScreenshot(["Google", "invisible eloy moreno"], title: "Invisible"))
        #expect(!CoverCheck.looksLikeScreenshot(["ELOY MORENO", "INVISIBLE"], title: "Invisible"))
        #expect(!CoverCheck.looksLikeScreenshot(["Cómo trabaja Google"], title: "Cómo trabaja Google"))
    }

    @Test func spanishEditionsComeFirst() throws {
        let json = """
        {"entries":[{"covers":[10],"languages":[{"key":"/languages/eng"}]},{"covers":"mal"},
         {"covers":[-1,20],"languages":[{"key":"/languages/spa"}]},{"title":"Sin portada"}]}
        """
        let expected = [OpenLibraryClient.coverURL(20), OpenLibraryClient.coverURL(10)].compactMap { $0 }
        #expect(try OpenLibraryClient.parseEditionCovers(Data(json.utf8)) == expected)
    }
}
