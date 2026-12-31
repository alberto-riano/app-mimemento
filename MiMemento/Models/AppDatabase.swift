import Foundation
import SwiftData

enum AppDatabase {
    static let schema = Schema([Entry.self])

    @MainActor static let shared: ModelContainer = {
        do {
            // Con el permiso de iCloud del modo pareja, SwiftData intentaría subir la biblioteca por su cuenta y no podría abrirla.
            // La biblioteca se queda en el iPhone, en el mismo archivo de siempre.
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none))
        } catch {
            fatalError("No se pudo abrir la base de datos: \(error)")
        }
    }()

    static func inMemory() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    /// Base de datos en memoria con unos ejemplos, para las vistas previas de Xcode.
    @MainActor static let preview: ModelContainer = {
        let container = try! inMemory()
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

    /// Libros de varios grosores, para ver la librería.
    static var sampleBooks: [Entry] {
        [
            ("Don Quijote de la Mancha", "Miguel de Cervantes", 1032), ("La casa de Bernarda Alba", "Federico García Lorca", 128),
            ("Cien años de soledad", "Gabriel García Márquez", 471), ("Nada", "Carmen Laforet", 304),
            ("La sombra del viento", "Carlos Ruiz Zafón", 576), ("Patria", "Fernando Aramburu", 648),
            ("El infinito en un junco", "Irene Vallejo", 452), ("Rayuela", "Julio Cortázar", 736),
            ("Pedro Páramo", "Juan Rulfo", 132), ("Los detectives salvajes", "Roberto Bolaño", 609),
            ("La tregua", "Mario Benedetti", 206), ("Fortunata y Jacinta", "Benito Pérez Galdós", 1120),
        ].map { Entry(kind: .book, title: $0.0, status: .finished, creator: $0.1, length: $0.2) }
    }
}
