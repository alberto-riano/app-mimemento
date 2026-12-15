import Foundation
import SwiftData

enum AppDatabase {
    static let schema = Schema([Entry.self])

    @MainActor static let shared: ModelContainer = {
        do {
            return try ModelContainer(for: schema)
        } catch {
            fatalError("No se pudo abrir la base de datos: \(error)")
        }
    }()

    /// Base de datos en memoria con unos ejemplos, para las vistas previas de Xcode.
    @MainActor static let preview: ModelContainer = {
        let container = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        for entry in Entry.samples { container.mainContext.insert(entry) }
        return container
    }()
}

extension Entry {
    static var samples: [Entry] {
        let dune = Entry(kind: .movie, title: "Dune: Parte dos", status: .finished, year: 2024, creator: "Denis Villeneuve", genres: ["Ciencia ficción"], length: 166)
        dune.rating = 8
        let severance = Entry(kind: .series, title: "Separación", status: .inProgress, originalTitle: "Severance", year: 2022, creator: "Dan Erickson", seasons: 2)
        severance.progress = 2
        let book = Entry(kind: .book, title: "El infinito en un junco", status: .pending, year: 2019, creator: "Irene Vallejo", length: 452)
        let show = Entry(kind: .musical, title: "El Rey León", status: .finished, creator: "Stage Entertainment")
        show.venue = "Teatro Lope de Vega"
        show.city = "Madrid"
        show.rating = 9
        return [dune, severance, book, show]
    }
}
