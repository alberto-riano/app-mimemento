import Foundation

/// Las dos mitades de la app: lo que se lee y lo que se ve.
enum LibrarySection: String, CaseIterable, Identifiable {
    case books, screen

    var id: String { rawValue }

    /// El teatro y los musicales también se ven, así que van con las películas y las series.
    var kinds: [MediaKind] {
        switch self {
        case .books: [.book]
        case .screen: [.movie, .series, .theater, .musical]
        }
    }

    var title: String {
        switch self {
        case .books: "Libros"
        case .screen: "Pelis y series"
        }
    }

    var symbol: String {
        switch self {
        case .books: "books.vertical.fill"
        case .screen: "film.stack.fill"
        }
    }

    var emptyTitle: String {
        switch self {
        case .books: "Todavía no hay libros"
        case .screen: "Todavía no hay pelis ni series"
        }
    }

    var emptyHint: String {
        switch self {
        case .books: "Añade uno con el botón + o importa tu biblioteca de Goodreads en Estadísticas > Ajustes."
        case .screen: "Añade películas, series u obras de teatro con el botón +."
        }
    }

    var searchPrompt: String {
        switch self {
        case .books: "Título, autor o género"
        case .screen: "Título, director o sala"
        }
    }

    var filters: [LibraryFilter] {
        switch self {
        case .books: [.all]
        case .screen: LibraryFilter.allCases
        }
    }

    /// Dónde se guarda el orden elegido.
    var orderKey: String {
        switch self {
        case .books: "booksOrder"
        case .screen: "screenOrder"
        }
    }

    /// Dónde se guarda si esta sección se ve en estantes o en lista.
    var shelfKey: String {
        switch self {
        case .books: "showsBookshelf"
        case .screen: "showsScreenShelf"
        }
    }
}
