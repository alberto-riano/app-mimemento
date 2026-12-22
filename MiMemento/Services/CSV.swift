import Foundation

enum CSV {
    /// Filas de un CSV, o de una tabla copiada de Numbers o Excel, que separan con tabuladores o punto y coma. Admite separadores, comillas dobladas y saltos de línea dentro de un campo entre comillas.
    static func rows(_ text: String) -> [[String]] {
        let quote = UInt8(ascii: "\""), separator = Self.separator(of: text), newline = UInt8(ascii: "\n"), carriage = UInt8(ascii: "\r")
        // Por bytes y no por caracteres: para Swift «\r\n» es un solo carácter.
        let bytes = Array(text.utf8)
        var rows: [[String]] = []
        var row: [String] = []
        var field: [UInt8] = []
        var isQuoted = false
        var index = 0

        func endField() {
            row.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
        }
        func endRow() {
            endField()
            if row != [""] { rows.append(row) }
            row = []
        }

        while index < bytes.count {
            let byte = bytes[index]
            if isQuoted {
                if byte != quote {
                    field.append(byte)
                } else if index + 1 < bytes.count, bytes[index + 1] == quote {
                    field.append(quote)
                    index += 1
                } else {
                    isQuoted = false
                }
            } else if byte == quote, field.isEmpty {
                // Solo abre comillas al principio del campo: el ISBN puede venir como ="978…" sin más comillas.
                isQuoted = true
            } else if byte == separator {
                endField()
            } else if byte == newline {
                endRow()
            } else if byte != carriage {
                field.append(byte)
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }

    /// El separador que más se repite en la cabecera.
    private static func separator(of text: String) -> UInt8 {
        let header = text.utf8.prefix { $0 != UInt8(ascii: "\n") && $0 != UInt8(ascii: "\r") }
        let candidates = [UInt8(ascii: ","), UInt8(ascii: "\t"), UInt8(ascii: ";")]
        let counts = candidates.map { candidate in (candidate, header.filter { $0 == candidate }.count) }
        return counts.max { $0.1 < $1.1 }?.0 ?? candidates[0]
    }
}
