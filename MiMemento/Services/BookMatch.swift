import Foundation

/// Decide si dos fichas de catálogos distintos son del mismo libro.
enum BookMatch {
    /// Compara los títulos sin mayúsculas, tildes, signos, paréntesis ni subtítulo: «Sapiens: De animales a dioses» vale para «Sapiens».
    static func isSameTitle(_ first: String, _ second: String) -> Bool {
        let key = titleKey(first)
        return !key.isEmpty && key == titleKey(second)
    }

    /// Igual de principio a fin, con su subtítulo y sus paréntesis.
    static func isExactTitle(_ first: String, _ second: String) -> Bool { letters(first) == letters(second) }

    private static func letters(_ text: String) -> String {
        LibraryService.normalize(text).filter { $0.isLetter || $0.isNumber }
    }

    /// El subtítulo va tras dos puntos o tras un punto: «Sapiens. De animales a dioses». El de «Dr. Jekyll» no cuenta.
    private static func titleKey(_ title: String) -> String {
        let main = title.replacingOccurrences(of: #"\([^()]*\)|\[[^\[\]]*\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(\w{4,})\.\s.*"#, with: "$1", options: .regularExpression)
            .split(separator: ":").first.map(String.init) ?? ""
        let key = letters(main)
        return key.isEmpty ? letters(title) : key
    }

    /// Basta con que coincida uno de los autores. Vale que a uno le falten iniciales o el segundo apellido.
    static func isSameAuthor(_ first: String, _ second: String) -> Bool {
        let others = names(second)
        return names(first).contains { name in
            others.contains { $0.isSubset(of: name) || name.isSubset(of: $0) }
        }
    }

    /// Las palabras de cada autor: «J.R.R. Tolkien & Otro» son [["tolkien"], ["otro"]].
    private static func names(_ authors: String) -> [Set<String>] {
        LibraryService.normalize(authors)
            .replacingOccurrences(of: #"\s(y|and)\s|[&;]"#, with: ",", options: .regularExpression)
            .split(separator: ",")
            .map { Set($0.split { !$0.isLetter }.map(String.init).filter { $0.count > 1 }) }
            .filter { !$0.isEmpty }
    }
}
