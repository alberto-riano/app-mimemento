import CoreGraphics
import Foundation

/// Lo que hace falta de una obra para dibujarla en el estante: los libros como tomos y lo demás como cajas de DVD. Es una copia, así que sigue siendo válida si se borra la ficha.
struct SpineBook: Identifiable, Equatable {
    let id: UUID
    let title: String
    let author: String
    /// Páginas de un libro o minutos de lo demás.
    let length: Int?
    let coverURL: URL?
    let rating: Int?
    var period: ReadingPeriod?
    var kind = MediaKind.book
    var seasons: Int?

    var isCase: Bool { kind != .book }

    /// Grosor del lomo según las páginas, los minutos o las temporadas. Sin el dato, uno intermedio.
    var thickness: CGFloat {
        switch kind {
        case .book:
            guard let length, length > 0 else { return 38 }
            return min(max(24 + CGFloat(length) * 0.036, 30), 64)
        case .series:
            return min(28 + CGFloat(max(seasons ?? 2, 1)) * 4, 64)
        case .movie, .theater, .musical:
            guard let length, length > 0 else { return 32 }
            return min(max(20 + CGFloat(length) * 0.1, 28), 42)
        }
    }

    /// Alto del lomo. Las cajas son todas iguales; los libros varían un poco, siempre igual para el mismo título.
    var height: CGFloat { isCase ? 166 : 146 + CGFloat(seed % 9) * 4 }

    /// Color hasta que se conoce el de la portada, o si no tiene.
    var fallbackColor: SpineColor { SpineColor.cloth[Int(seed / 9 % UInt64(SpineColor.cloth.count))] }

    /// FNV-1a del título. `hashValue` no sirve porque cambia en cada arranque.
    private var seed: UInt64 {
        title.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 } >> 8
    }
}

extension SpineBook {
    init(_ entry: Entry) {
        self.init(
            id: entry.id, title: entry.title, author: entry.creator, length: entry.length,
            coverURL: entry.coverURL, rating: entry.rating, period: entry.readingPeriod,
            kind: entry.kind, seasons: entry.seasons
        )
    }
}

/// Un estante: los libros que caben a lo ancho.
struct ShelfRow: Identifiable, Equatable {
    var books: [SpineBook]
    var id: UUID? { books.first?.id }

    static let spacing: CGFloat = 1.5

    /// Reparte los libros en estantes, en orden, sin pasar de `width`.
    static func rows(_ books: [SpineBook], width: CGFloat) -> [ShelfRow] {
        var rows: [ShelfRow] = []
        var used: CGFloat = 0
        for book in books {
            if !rows.isEmpty, used + spacing + book.thickness <= width {
                rows[rows.count - 1].books.append(book)
                used += spacing + book.thickness
            } else {
                rows.append(ShelfRow(books: [book]))
                used = book.thickness
            }
        }
        return rows
    }
}

/// Color de un lomo, en sRGB de 0 a 1.
struct SpineColor: Equatable, Codable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    /// Telas de encuadernar: granate, azul marino, verde botella, ocre, ciruela, petróleo, teja y gris pizarra.
    static let cloth = [
        SpineColor(hex: 0x7B2D35), SpineColor(hex: 0x24405F), SpineColor(hex: 0x2F5743), SpineColor(hex: 0xB9873A),
        SpineColor(hex: 0x5B3A5E), SpineColor(hex: 0x21616A), SpineColor(hex: 0xA5502F), SpineColor(hex: 0x4A525C),
    ]

    /// Si el texto se lee mejor en oscuro que en blanco (contraste WCAG).
    var prefersDarkText: Bool {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue) > 0.179
    }

    /// Sitio en un estante ordenado por color: primero como el arcoíris y al final los grises, del blanco al negro.
    var shelfOrder: Double {
        let high = max(red, green, blue), low = min(red, green, blue), chroma = high - low
        guard chroma > 0.1 else { return 100 + (1 - high) }
        let sextant: Double = if high == red {
            (green - blue) / chroma
        } else if high == green {
            (blue - red) / chroma + 2
        } else {
            (red - green) / chroma + 4
        }
        // En tramos de 15 grados centrados en cada color, y dentro de cada uno de claro a oscuro. El rojo queda entero al principio.
        let tone = Int((sextant * 4).rounded() + 24) % 24
        return Double(tone) * 2 + (1 - high)
    }

    /// Color que domina en unos píxeles RGBA de 8 bits. Los colores vivos pesan más que los grises, blancos y negros.
    static func dominant(rgba pixels: [UInt8]) -> SpineColor? {
        struct Bin { var red = 0.0, green = 0.0, blue = 0.0, count = 0.0, weight = 0.0 }
        var bins = [Bin](repeating: Bin(), count: 64)
        for index in stride(from: 0, to: pixels.count - 3, by: 4) where pixels[index + 3] > 127 {
            let (red, green, blue) = (pixels[index], pixels[index + 1], pixels[index + 2])
            let bin = Int(red >> 6) << 4 | Int(green >> 6) << 2 | Int(blue >> 6)
            let chroma = Double(max(red, green, blue) - min(red, green, blue)) / 255
            bins[bin].red += Double(red)
            bins[bin].green += Double(green)
            bins[bin].blue += Double(blue)
            bins[bin].count += 1
            bins[bin].weight += 0.25 + chroma
        }
        guard let top = bins.max(by: { $0.weight < $1.weight }), top.count > 0 else { return nil }
        let total = top.count * 255
        return SpineColor(red: top.red / total, green: top.green / total, blue: top.blue / total)
    }
}

extension SpineColor {
    init(hex: UInt32) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255,
            green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
