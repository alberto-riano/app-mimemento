/// De qué está hecha la librería. Vale para los libros y para las pelis y series.
enum ShelfStyle: String, CaseIterable, Identifiable {
    case automatic, oak, walnut, white

    static let defaultsKey = "shelfStyle"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automática"
        case .oak: "Madera clara"
        case .walnut: "Nogal"
        case .white: "Blanca"
        }
    }
}
